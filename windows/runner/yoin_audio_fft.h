#pragma once

#include <windows.h>
#include <objbase.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <mmreg.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <thread>
#include <vector>

#pragma comment(lib, "ole32.lib")

namespace yoin {

inline constexpr size_t kFftSize = 1024;
inline constexpr size_t kBandCount = 64;
inline constexpr size_t kWaveCount = 64;
// Layout: [0..63] bands, [64..127] waveform, [128] bass, [129] mid,
//         [130] treble, [131] vuLeft, [132] vuRight, [133] isActive
inline constexpr size_t kTotalFloats = kBandCount + kWaveCount + 6;
inline constexpr float kPi = 3.14159265358979323846f;

inline constexpr GUID kSubTypeIeeeFloat = {
    0x00000003, 0x0000, 0x0010,
    {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}};
inline constexpr GUID kSubTypePcm = {
    0x00000001, 0x0000, 0x0010,
    {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}};

template <typename T>
inline void SafeRelease(T** ptr) {
  if (ptr != nullptr && *ptr != nullptr) {
    (*ptr)->Release();
    *ptr = nullptr;
  }
}

class AudioFftEngine {
 public:
  AudioFftEngine()
      : window_(kFftSize, 0.0f),
        ring_mono_(kFftSize, 0.0f),
        fft_re_(kFftSize, 0.0f),
        fft_im_(kFftSize, 0.0f),
        bands_(kBandCount, 0.0f),
        wave_(kWaveCount, 0.0f),
        snapshot_(kTotalFloats, 0.0f) {
    for (size_t idx = 0; idx < kFftSize; ++idx) {
      window_[idx] = 0.5f * (1.0f - std::cos(2.0f * kPi *
                                             static_cast<float>(idx) /
                                             static_cast<float>(kFftSize - 1)));
    }
  }

  ~AudioFftEngine() { Stop(); }

  AudioFftEngine(const AudioFftEngine&) = delete;
  AudioFftEngine& operator=(const AudioFftEngine&) = delete;

  void Start() {
    if (!running_.exchange(true)) {
      worker_ = std::thread([this]() { CaptureLoop(); });
    }
  }

  void Stop() {
    if (running_.exchange(false)) {
      if (worker_.joinable()) {
        worker_.join();
      }
      std::lock_guard<std::mutex> lock(mutex_);
      std::fill(snapshot_.begin(), snapshot_.end(), 0.0f);
    }
  }

  std::vector<uint8_t> GetFrameBytes() const {
    std::vector<uint8_t> out(kTotalFloats * sizeof(float));
    std::lock_guard<std::mutex> lock(mutex_);
    std::memcpy(out.data(), snapshot_.data(), out.size());
    return out;
  }

 private:
  static bool DetectFormat(const WAVEFORMATEX* pwfx, bool& is_float,
                           WORD& bytes_per_sample) {
    if (pwfx == nullptr || pwfx->nChannels == 0) return false;
    bytes_per_sample = static_cast<WORD>(pwfx->wBitsPerSample / 8);
    if (pwfx->wFormatTag == WAVE_FORMAT_IEEE_FLOAT) {
      is_float = true;
      return bytes_per_sample == 4;
    }
    if (pwfx->wFormatTag == WAVE_FORMAT_PCM) {
      is_float = false;
      return bytes_per_sample == 2 || bytes_per_sample == 3 ||
             bytes_per_sample == 4;
    }
    if (pwfx->wFormatTag == WAVE_FORMAT_EXTENSIBLE && pwfx->cbSize >= 22) {
      const auto* ext = reinterpret_cast<const WAVEFORMATEXTENSIBLE*>(pwfx);
      if (IsEqualGUID(ext->SubFormat, kSubTypeIeeeFloat) != FALSE) {
        is_float = true;
        return bytes_per_sample == 4;
      }
      if (IsEqualGUID(ext->SubFormat, kSubTypePcm) != FALSE) {
        is_float = false;
        return bytes_per_sample == 2 || bytes_per_sample == 3 ||
               bytes_per_sample == 4;
      }
    }
    return false;
  }

  static float ReadSample(const BYTE* frame_ptr, size_t ch,
                          WORD bytes_per_sample, bool is_float) {
    const BYTE* p = frame_ptr + ch * static_cast<size_t>(bytes_per_sample);
    if (is_float && bytes_per_sample == 4) {
      float v = 0.0f;
      std::memcpy(&v, p, 4);
      if (!std::isfinite(v)) return 0.0f;
      return std::clamp(v, -1.0f, 1.0f);
    }
    if (!is_float && bytes_per_sample == 2) {
      int16_t v = 0;
      std::memcpy(&v, p, 2);
      return static_cast<float>(v) / 32768.0f;
    }
    if (!is_float && bytes_per_sample == 3) {
      const int32_t v =
          static_cast<int32_t>(p[0]) | (static_cast<int32_t>(p[1]) << 8) |
          (static_cast<int32_t>(static_cast<int8_t>(p[2])) << 16);
      return static_cast<float>(v) / 8388608.0f;
    }
    if (!is_float && bytes_per_sample == 4) {
      int32_t v = 0;
      std::memcpy(&v, p, 4);
      return static_cast<float>(v) / 2147483648.0f;
    }
    return 0.0f;
  }

  static void ComputeFft(std::vector<float>& re, std::vector<float>& im) {
    const size_t n = re.size();
    size_t j = 0;
    for (size_t i = 1; i < n; ++i) {
      size_t bit = n >> 1;
      for (; (j & bit) != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        std::swap(re[i], re[j]);
        std::swap(im[i], im[j]);
      }
    }
    for (size_t len = 2; len <= n; len <<= 1) {
      const float ang = -2.0f * kPi / static_cast<float>(len);
      const float wlen_re = std::cos(ang);
      const float wlen_im = std::sin(ang);
      const size_t half = len >> 1;
      for (size_t i = 0; i < n; i += len) {
        float w_re = 1.0f;
        float w_im = 0.0f;
        for (size_t k = 0; k < half; ++k) {
          const float u_re = re[i + k];
          const float u_im = im[i + k];
          const float v_re = re[i + k + half] * w_re - im[i + k + half] * w_im;
          const float v_im = re[i + k + half] * w_im + im[i + k + half] * w_re;
          re[i + k] = u_re + v_re;
          im[i + k] = u_im + v_im;
          re[i + k + half] = u_re - v_re;
          im[i + k + half] = u_im - v_im;
          const float next_w_re = w_re * wlen_re - w_im * wlen_im;
          w_im = w_re * wlen_im + w_im * wlen_re;
          w_re = next_w_re;
        }
      }
    }
  }

  void PublishSnapshot(float active_flag) {
    std::lock_guard<std::mutex> lock(mutex_);
    for (size_t b = 0; b < kBandCount; ++b) {
      snapshot_[b] = bands_[b];
    }
    for (size_t w = 0; w < kWaveCount; ++w) {
      snapshot_[kBandCount + w] = wave_[w];
    }
    snapshot_[kBandCount + kWaveCount + 0] = bass_;
    snapshot_[kBandCount + kWaveCount + 1] = mid_;
    snapshot_[kBandCount + kWaveCount + 2] = treble_;
    snapshot_[kBandCount + kWaveCount + 3] = vu_l_;
    snapshot_[kBandCount + kWaveCount + 4] = vu_r_;
    snapshot_[kBandCount + kWaveCount + 5] = active_flag;
  }

  void ProcessSpectrum(uint32_t sample_rate, float rms_l, float rms_r) {
    for (size_t i = 0; i < kFftSize; ++i) {
      const size_t src = (ring_pos_ + i) % kFftSize;
      fft_re_[i] = ring_mono_[src] * window_[i];
      fft_im_[i] = 0.0f;
    }
    ComputeFft(fft_re_, fft_im_);

    const size_t max_bin = kFftSize / 2;
    const float sr = static_cast<float>(sample_rate > 0 ? sample_rate : 48000);
    const float f_min = 28.0f;
    const float f_max = (std::min)(16000.0f, sr * 0.48f);
    const float norm_scale = 4.0f / static_cast<float>(kFftSize);

    for (size_t b = 0; b < kBandCount; ++b) {
      const float t0 = static_cast<float>(b) / static_cast<float>(kBandCount);
      const float t1 =
          static_cast<float>(b + 1) / static_cast<float>(kBandCount);
      const float f0 = f_min * std::pow(f_max / f_min, t0);
      const float f1 = f_min * std::pow(f_max / f_min, t1);
      size_t bin0 = static_cast<size_t>(f0 * static_cast<float>(kFftSize) / sr);
      size_t bin1 = static_cast<size_t>(f1 * static_cast<float>(kFftSize) / sr);
      bin0 = std::clamp(bin0, static_cast<size_t>(1), max_bin - 1);
      if (bin1 <= bin0) bin1 = bin0 + 1;
      bin1 = (std::min)(bin1, max_bin);

      float peak_mag = 0.0f;
      for (size_t bin = bin0; bin < bin1; ++bin) {
        const float mag =
            std::sqrt(fft_re_[bin] * fft_re_[bin] + fft_im_[bin] * fft_im_[bin]);
        if (mag > peak_mag) peak_mag = mag;
      }

      const float tilt = 1.0f + 2.4f * t0;
      const float amp = peak_mag * norm_scale * tilt;
      const float db = 20.0f * std::log10(amp + 1e-6f);
      float target = std::clamp((db + 58.0f) / 54.0f, 0.0f, 1.0f);
      target = std::pow(target, 1.15f);

      const float prev = bands_[b];
      bands_[b] = (target > prev) ? (0.68f * target + 0.32f * prev)
                                  : (0.20f * target + 0.80f * prev);
    }

    // Time-domain waveform snapshot (newest 512 samples -> 64 crisp points)
    const size_t wave_span = 512;
    const size_t stride = wave_span / kWaveCount;
    for (size_t w = 0; w < kWaveCount; ++w) {
      const size_t back = wave_span - w * stride;
      const size_t src = (ring_pos_ + kFftSize - back) % kFftSize;
      const float target = std::clamp(ring_mono_[src] * 1.35f, -1.0f, 1.0f);
      wave_[w] = 0.65f * target + 0.35f * wave_[w];
    }

    float b_sum = 0.0f;
    for (size_t i = 0; i < 10; ++i) b_sum += bands_[i];
    const float b_raw = b_sum / 10.0f;
    bass_ = (b_raw > bass_) ? (0.72f * b_raw + 0.28f * bass_)
                            : (0.22f * b_raw + 0.78f * bass_);

    float m_sum = 0.0f;
    for (size_t i = 10; i < 34; ++i) m_sum += bands_[i];
    const float m_raw = m_sum / 24.0f;
    mid_ = (m_raw > mid_) ? (0.62f * m_raw + 0.38f * mid_)
                          : (0.22f * m_raw + 0.78f * mid_);

    float h_sum = 0.0f;
    for (size_t i = 34; i < 58; ++i) h_sum += bands_[i];
    const float h_raw = h_sum / 24.0f;
    treble_ = (h_raw > treble_) ? (0.62f * h_raw + 0.38f * treble_)
                                : (0.22f * h_raw + 0.78f * treble_);

    const float tl = std::clamp(std::sqrt(rms_l) * 1.65f, 0.0f, 1.0f);
    const float tr = std::clamp(std::sqrt(rms_r) * 1.65f, 0.0f, 1.0f);
    vu_l_ = (tl > vu_l_) ? (0.45f * tl + 0.55f * vu_l_)
                         : (0.12f * tl + 0.88f * vu_l_);
    vu_r_ = (tr > vu_r_) ? (0.45f * tr + 0.55f * vu_r_)
                         : (0.12f * tr + 0.88f * vu_r_);
  }

  void DecayAll() {
    for (size_t b = 0; b < kBandCount; ++b) {
      bands_[b] = (bands_[b] < 0.002f) ? 0.0f : bands_[b] * 0.86f;
    }
    for (size_t w = 0; w < kWaveCount; ++w) {
      wave_[w] = (std::fabs(wave_[w]) < 0.002f) ? 0.0f : wave_[w] * 0.80f;
    }
    bass_ = (bass_ < 0.002f) ? 0.0f : bass_ * 0.86f;
    mid_ = (mid_ < 0.002f) ? 0.0f : mid_ * 0.86f;
    treble_ = (treble_ < 0.002f) ? 0.0f : treble_ * 0.86f;
    vu_l_ = (vu_l_ < 0.002f) ? 0.0f : vu_l_ * 0.88f;
    vu_r_ = (vu_r_ < 0.002f) ? 0.0f : vu_r_ * 0.88f;
  }

  void CaptureLoop() {
    const HRESULT co_hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const bool need_uninit = (co_hr == S_OK || co_hr == S_FALSE);

    while (running_.load()) {
      IMMDeviceEnumerator* enumerator = nullptr;
      IMMDevice* device = nullptr;
      IAudioClient* client = nullptr;
      IAudioCaptureClient* capture = nullptr;
      WAVEFORMATEX* pwfx = nullptr;

      HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                    CLSCTX_ALL, __uuidof(IMMDeviceEnumerator),
                                    reinterpret_cast<void**>(&enumerator));
      if (SUCCEEDED(hr)) {
        hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
      }
      if (SUCCEEDED(hr)) {
        hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                              reinterpret_cast<void**>(&client));
      }
      if (SUCCEEDED(hr)) {
        hr = client->GetMixFormat(&pwfx);
      }

      bool is_float = false;
      WORD bytes_per_sample = 0;
      const bool fmt_ok =
          SUCCEEDED(hr) && DetectFormat(pwfx, is_float, bytes_per_sample);

      if (fmt_ok) {
        hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED,
                                AUDCLNT_STREAMFLAGS_LOOPBACK, 1000000, 0, pwfx,
                                nullptr);
      } else {
        hr = E_FAIL;
      }

      if (SUCCEEDED(hr)) {
        hr = client->GetService(__uuidof(IAudioCaptureClient),
                                reinterpret_cast<void**>(&capture));
      }
      if (SUCCEEDED(hr)) {
        hr = client->Start();
      }

      if (FAILED(hr)) {
        if (pwfx != nullptr) CoTaskMemFree(pwfx);
        SafeRelease(&capture);
        SafeRelease(&client);
        SafeRelease(&device);
        SafeRelease(&enumerator);
        DecayAll();
        PublishSnapshot(0.0f);
        Sleep(400);
        continue;
      }

      const size_t channels = static_cast<size_t>(pwfx->nChannels);
      const uint32_t sample_rate = pwfx->nSamplesPerSec;
      const size_t frame_bytes = channels * static_cast<size_t>(bytes_per_sample);
      int silent_ticks = 0;

      while (running_.load()) {
        UINT32 packet_len = 0;
        hr = capture->GetNextPacketSize(&packet_len);
        if (FAILED(hr)) {
          break;
        }

        double sum_l_sq = 0.0;
        double sum_r_sq = 0.0;
        size_t total_frames = 0;
        bool had_non_silent = false;

        while (packet_len > 0 && running_.load()) {
          BYTE* data = nullptr;
          UINT32 num_frames = 0;
          DWORD flags = 0;
          hr = capture->GetBuffer(&data, &num_frames, &flags, nullptr, nullptr);
          if (FAILED(hr)) {
            packet_len = 0;
            break;
          }

          const bool is_silent = (flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0;
          for (UINT32 f = 0; f < num_frames; ++f) {
            float l = 0.0f;
            float r = 0.0f;
            if (!is_silent && data != nullptr) {
              const BYTE* fptr = data + static_cast<size_t>(f) * frame_bytes;
              l = ReadSample(fptr, 0, bytes_per_sample, is_float);
              r = (channels > 1)
                      ? ReadSample(fptr, 1, bytes_per_sample, is_float)
                      : l;
            }
            const float mono = 0.5f * (l + r);
            ring_mono_[ring_pos_] = mono;
            ring_pos_ = (ring_pos_ + 1) % kFftSize;
            sum_l_sq += static_cast<double>(l) * static_cast<double>(l);
            sum_r_sq += static_cast<double>(r) * static_cast<double>(r);
            if (!is_silent && (std::fabs(l) > 1e-4f || std::fabs(r) > 1e-4f)) {
              had_non_silent = true;
            }
          }
          total_frames += static_cast<size_t>(num_frames);

          capture->ReleaseBuffer(num_frames);
          hr = capture->GetNextPacketSize(&packet_len);
          if (FAILED(hr)) break;
        }

        if (FAILED(hr)) {
          break;
        }

        if (total_frames > 0 && had_non_silent) {
          silent_ticks = 0;
          const float rms_l =
              static_cast<float>(sum_l_sq / static_cast<double>(total_frames));
          const float rms_r =
              static_cast<float>(sum_r_sq / static_cast<double>(total_frames));
          ProcessSpectrum(sample_rate, rms_l, rms_r);
          PublishSnapshot(1.0f);
        } else {
          ++silent_ticks;
          DecayAll();
          PublishSnapshot(silent_ticks < 24 ? 1.0f : 0.0f);
        }

        Sleep(8);
      }

      client->Stop();
      if (pwfx != nullptr) CoTaskMemFree(pwfx);
      SafeRelease(&capture);
      SafeRelease(&client);
      SafeRelease(&device);
      SafeRelease(&enumerator);
    }

    if (need_uninit) {
      CoUninitialize();
    }
  }

  std::vector<float> window_;
  std::vector<float> ring_mono_;
  std::vector<float> fft_re_;
  std::vector<float> fft_im_;
  size_t ring_pos_ = 0;

  std::vector<float> bands_;
  std::vector<float> wave_;
  float bass_ = 0.0f;
  float mid_ = 0.0f;
  float treble_ = 0.0f;
  float vu_l_ = 0.0f;
  float vu_r_ = 0.0f;

  mutable std::mutex mutex_;
  std::vector<float> snapshot_;

  std::atomic<bool> running_{false};
  std::thread worker_;
};

}  // namespace yoin