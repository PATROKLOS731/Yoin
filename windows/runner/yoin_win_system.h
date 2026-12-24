#pragma once

#include <windows.h>
#include <shellapi.h>
#include <shobjidl.h>
#include <shlwapi.h>
#include <shcore.h>
#include <roapi.h>
#include <wrl/client.h>
#include <wrl/event.h>
#include <wrl/wrappers/corewrappers.h>
#include <windows.media.h>
#include <windows.storage.streams.h>
#include <systemmediatransportcontrolsinterop.h>

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <functional>
#include <string>
#include <vector>

#include "resource.h"

#pragma comment(lib, "runtimeobject.lib")
#pragma comment(lib, "shcore.lib")
#pragma comment(lib, "shlwapi.lib")
#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "gdi32.lib")
#pragma comment(lib, "user32.lib")

namespace yoin {

class WinSystemIntegration {
 public:
  static constexpr UINT kMsgTrayIcon = WM_APP + 201;
  static constexpr UINT kMsgMediaCmd = WM_APP + 202;
  static constexpr ULONG_PTR kCopyDataOpenFiles = 0x594F494E;

  static constexpr UINT kThumbPrevId = 1001;
  static constexpr UINT kThumbPlayPauseId = 1002;
  static constexpr UINT kThumbNextId = 1003;

  static constexpr UINT kMenuPlayPauseId = 2001;
  static constexpr UINT kMenuNextId = 2002;
  static constexpr UINT kMenuPrevId = 2003;
  static constexpr UINT kMenuShowId = 2004;
  static constexpr UINT kMenuQuitId = 2005;

  enum MediaCmd : WPARAM {
    kCmdPlay = 1,
    kCmdPause = 2,
    kCmdTogglePlayPause = 3,
    kCmdNext = 4,
    kCmdPrev = 5,
    kCmdStop = 6,
  };

  using CommandCallback = std::function<void(const std::string&)>;
  using OpenFilesCallback = std::function<void(const std::vector<std::string>&)>;

  WinSystemIntegration() = default;
  ~WinSystemIntegration() { Shutdown(); }

  WinSystemIntegration(const WinSystemIntegration&) = delete;
  WinSystemIntegration& operator=(const WinSystemIntegration&) = delete;

  void Initialize(HWND hwnd, CommandCallback on_command) {
    if (initialized_ || hwnd == nullptr) return;
    hwnd_ = hwnd;
    on_command_ = std::move(on_command);
    initialized_ = true;

    taskbar_created_msg_ = RegisterWindowMessageW(L"TaskbarButtonCreated");
    CreateGlyphIcons();
    AddTrayIcon();
    InitSmtc();
    InitTaskbar();
    DragAcceptFiles(hwnd_, TRUE);
  }

  void Shutdown() {
    if (!initialized_) return;
    initialized_ = false;

    if (smtc_) {
      if (smtc_token_registered_) {
        smtc_->remove_ButtonPressed(smtc_token_);
        smtc_token_registered_ = false;
      }
      smtc_.Reset();
    }
    updater_.Reset();
    music_props_.Reset();

    if (taskbar_) {
      if (hwnd_ != nullptr) {
        taskbar_->SetProgressState(hwnd_, TBPF_NOPROGRESS);
      }
      taskbar_.Reset();
    }

    if (hwnd_ != nullptr) {
      DragAcceptFiles(hwnd_, FALSE);
    }
    RemoveTrayIcon();
    DestroyGlyphIcons();
    hwnd_ = nullptr;
  }

  void SetCloseToTray(bool enabled) { close_to_tray_ = enabled; }

  void SetOpenFilesCallback(OpenFilesCallback cb) {
    on_open_files_ = std::move(cb);
  }

  void OpenExternalUrl(const std::string& url) {
    if (url.empty()) return;
    std::wstring wide = Utf8ToWide(url);
    if (wide.empty()) return;
    ShellExecuteW(nullptr, L"open", wide.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
  }

  void ShowAndFocus() {
    if (hwnd_ == nullptr) return;
    if (!IsWindowVisible(hwnd_)) {
      ShowWindow(hwnd_, SW_SHOW);
    }
    if (IsIconic(hwnd_)) {
      ShowWindow(hwnd_, SW_RESTORE);
    }
    SetForegroundWindow(hwnd_);
    BringWindowToTop(hwnd_);
    RedrawWindow(hwnd_, nullptr, nullptr,
                 RDW_INVALIDATE | RDW_UPDATENOW | RDW_ALLCHILDREN);
  }

  void RequestQuit() {
    really_quit_ = true;
    if (hwnd_ != nullptr) {
      PostMessage(hwnd_, WM_CLOSE, 0, 0);
    }
  }

  void UpdateMetadata(const std::string& title,
                      const std::string& artist,
                      const std::string& album,
                      const std::vector<uint8_t>& art_bytes,
                      bool update_art) {
    title_w_ = Utf8ToWide(title.empty() ? "Yoin" : title);
    artist_w_ = Utf8ToWide(artist);
    album_w_ = Utf8ToWide(album);

    UpdateTrayTooltip();

    if (!updater_ || !music_props_) return;

    updater_->put_Type(ABI::Windows::Media::MediaPlaybackType_Music);

    Microsoft::WRL::Wrappers::HString h_title;
    Microsoft::WRL::Wrappers::HString h_artist;
    Microsoft::WRL::Wrappers::HString h_album;

    if (SUCCEEDED(h_title.Set(title_w_.c_str(),
                              static_cast<unsigned int>(title_w_.size())))) {
      music_props_->put_Title(h_title.Get());
    }
    if (SUCCEEDED(h_artist.Set(artist_w_.c_str(),
                               static_cast<unsigned int>(artist_w_.size())))) {
      music_props_->put_Artist(h_artist.Get());
    }

    if (update_art) {
      if (art_bytes.empty()) {
        updater_->put_Thumbnail(nullptr);
      } else {
        ApplyThumbnailBytes(art_bytes);
      }
    }

    updater_->Update();
  }

  void UpdatePlayback(bool is_playing, bool has_track) {
    is_playing_ = is_playing;
    has_track_ = has_track;

    if (smtc_) {
      const auto status = !has_track
                              ? ABI::Windows::Media::MediaPlaybackStatus_Stopped
                              : (is_playing
                                     ? ABI::Windows::Media::MediaPlaybackStatus_Playing
                                     : ABI::Windows::Media::MediaPlaybackStatus_Paused);
      smtc_->put_PlaybackStatus(status);
      smtc_->put_IsEnabled(TRUE);
      smtc_->put_IsPlayEnabled(TRUE);
      smtc_->put_IsPauseEnabled(TRUE);
      smtc_->put_IsNextEnabled(has_track ? TRUE : FALSE);
      smtc_->put_IsPreviousEnabled(has_track ? TRUE : FALSE);
    }

    UpdateThumbBarPlayPause();
    UpdateTrayTooltip();

    if (taskbar_ && hwnd_ != nullptr) {
      if (!has_track) {
        taskbar_->SetProgressState(hwnd_, TBPF_NOPROGRESS);
      } else {
        taskbar_->SetProgressState(hwnd_,
                                   is_playing ? TBPF_NORMAL : TBPF_PAUSED);
      }
    }
  }

  void UpdateProgress(int64_t position_ms, int64_t duration_ms) {
    if (!taskbar_ || hwnd_ == nullptr || !has_track_) return;
    if (duration_ms <= 0) {
      taskbar_->SetProgressState(hwnd_, TBPF_NOPROGRESS);
      return;
    }
    const ULONGLONG pos =
        static_cast<ULONGLONG>(position_ms < 0 ? 0 : position_ms);
    const ULONGLONG dur = static_cast<ULONGLONG>(duration_ms);
    const ULONGLONG clamped = pos > dur ? dur : pos;
    taskbar_->SetProgressState(hwnd_, is_playing_ ? TBPF_NORMAL : TBPF_PAUSED);
    taskbar_->SetProgressValue(hwnd_, clamped, dur);
  }

  // Returns true if the message was completely handled (use out_result).
  bool HandleMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam,
                     LRESULT& out_result) {
    if (!initialized_) return false;

    if (taskbar_created_msg_ != 0 && message == taskbar_created_msg_) {
      AddTrayIcon();
      taskbar_buttons_added_ = false;
      InitTaskbar();
      out_result = 0;
      return true;
    }

    switch (message) {
      case kMsgTrayIcon:
        if (lparam == WM_LBUTTONUP || lparam == WM_LBUTTONDBLCLK) {
          ShowAndFocus();
        } else if (lparam == WM_RBUTTONUP || lparam == WM_CONTEXTMENU) {
          ShowTrayMenu();
        }
        out_result = 0;
        return true;

      case WM_COPYDATA: {
        const auto* cds = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
        if (cds != nullptr && cds->dwData == kCopyDataOpenFiles) {
          ShowAndFocus();
          if (cds->cbData > 0 && cds->lpData != nullptr && on_open_files_) {
            std::string payload(reinterpret_cast<const char*>(cds->lpData),
                                static_cast<size_t>(cds->cbData));
            std::vector<std::string> paths;
            size_t start = 0;
            while (start < payload.size()) {
              size_t end = payload.find('\n', start);
              if (end == std::string::npos) end = payload.size();
              if (end > start) {
                paths.push_back(payload.substr(start, end - start));
              }
              start = end + 1;
            }
            if (!paths.empty()) {
              on_open_files_(paths);
            }
          }
          out_result = TRUE;
          return true;
        }
        break;
      }

      case WM_DROPFILES: {
        HDROP hdrop = reinterpret_cast<HDROP>(wparam);
        if (hdrop != nullptr) {
          const UINT count = DragQueryFileW(hdrop, 0xFFFFFFFF, nullptr, 0);
          std::vector<std::string> paths;
          paths.reserve(count);
          for (UINT i = 0; i < count; ++i) {
            const UINT len = DragQueryFileW(hdrop, i, nullptr, 0);
            if (len > 0) {
              std::wstring buf(len + 1, L'\0');
              if (DragQueryFileW(hdrop, i, &buf[0], len + 1) > 0) {
                buf.resize(len);
                std::string u8 = WideToUtf8(buf);
                if (!u8.empty()) paths.push_back(std::move(u8));
              }
            }
          }
          DragFinish(hdrop);
          if (!paths.empty() && on_open_files_) {
            ShowAndFocus();
            on_open_files_(paths);
          }
        }
        out_result = 0;
        return true;
      }

      case kMsgMediaCmd:
        DispatchMediaCommand(wparam);
        out_result = 0;
        return true;

      case WM_COMMAND:
        if (HIWORD(wparam) == THBN_CLICKED) {
          switch (LOWORD(wparam)) {
            case kThumbPrevId:
              DispatchMediaCommand(kCmdPrev);
              out_result = 0;
              return true;
            case kThumbPlayPauseId:
              DispatchMediaCommand(kCmdTogglePlayPause);
              out_result = 0;
              return true;
            case kThumbNextId:
              DispatchMediaCommand(kCmdNext);
              out_result = 0;
              return true;
          }
        }
        break;

      case WM_APPCOMMAND: {
        const short cmd = GET_APPCOMMAND_LPARAM(lparam);
        switch (cmd) {
          case APPCOMMAND_MEDIA_PLAY_PAUSE:
            DispatchMediaCommand(kCmdTogglePlayPause);
            out_result = TRUE;
            return true;
          case APPCOMMAND_MEDIA_PLAY:
            DispatchMediaCommand(kCmdPlay);
            out_result = TRUE;
            return true;
          case APPCOMMAND_MEDIA_PAUSE:
            DispatchMediaCommand(kCmdPause);
            out_result = TRUE;
            return true;
          case APPCOMMAND_MEDIA_NEXTTRACK:
            DispatchMediaCommand(kCmdNext);
            out_result = TRUE;
            return true;
          case APPCOMMAND_MEDIA_PREVIOUSTRACK:
            DispatchMediaCommand(kCmdPrev);
            out_result = TRUE;
            return true;
          case APPCOMMAND_MEDIA_STOP:
            DispatchMediaCommand(kCmdStop);
            out_result = TRUE;
            return true;
          default:
            break;
        }
        break;
      }

      case WM_QUERYENDSESSION:
        really_quit_ = true;
        out_result = TRUE;
        return true;

      case WM_ENDSESSION:
        if (wparam == TRUE) {
          really_quit_ = true;
        }
        break;

      case WM_CLOSE:
        if (!really_quit_ && close_to_tray_) {
          ShowWindow(hwnd, SW_HIDE);
          out_result = 0;
          return true;
        }
        break;

      default:
        break;
    }

    return false;
  }

 private:
  static std::wstring Utf8ToWide(const std::string& s) {
    if (s.empty()) return {};
    const int len = MultiByteToWideChar(CP_UTF8, 0, s.c_str(),
                                        static_cast<int>(s.size()), nullptr, 0);
    if (len <= 0) return {};
    std::wstring out(static_cast<size_t>(len), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()),
                        &out[0], len);
    return out;
  }

  static std::string WideToUtf8(const std::wstring& ws) {
    if (ws.empty()) return {};
    const int len = WideCharToMultiByte(
        CP_UTF8, 0, ws.c_str(), static_cast<int>(ws.size()),
        nullptr, 0, nullptr, nullptr);
    if (len <= 0) return {};
    std::string out(static_cast<size_t>(len), '\0');
    WideCharToMultiByte(
        CP_UTF8, 0, ws.c_str(), static_cast<int>(ws.size()),
        &out[0], len, nullptr, nullptr);
    return out;
  }

  void DispatchMediaCommand(WPARAM cmd) {
    if (!on_command_) return;
    switch (cmd) {
      case kCmdPlay:
        on_command_("play");
        break;
      case kCmdPause:
        on_command_("pause");
        break;
      case kCmdTogglePlayPause:
        on_command_("togglePlayPause");
        break;
      case kCmdNext:
        on_command_("next");
        break;
      case kCmdPrev:
        on_command_("previous");
        break;
      case kCmdStop:
        on_command_("stop");
        break;
      default:
        break;
    }
  }

  void InitSmtc() {
    Microsoft::WRL::Wrappers::HString class_id;
    if (FAILED(class_id.Set(RuntimeClass_Windows_Media_SystemMediaTransportControls))) {
      return;
    }

    Microsoft::WRL::ComPtr<ISystemMediaTransportControlsInterop> interop;
    if (FAILED(RoGetActivationFactory(class_id.Get(), IID_PPV_ARGS(&interop))) ||
        !interop) {
      return;
    }

    if (FAILED(interop->GetForWindow(hwnd_, IID_PPV_ARGS(&smtc_))) || !smtc_) {
      return;
    }

    smtc_->put_IsEnabled(TRUE);
    smtc_->put_IsPlayEnabled(TRUE);
    smtc_->put_IsPauseEnabled(TRUE);
    smtc_->put_IsNextEnabled(TRUE);
    smtc_->put_IsPreviousEnabled(TRUE);
    smtc_->put_IsStopEnabled(FALSE);
    smtc_->put_PlaybackStatus(ABI::Windows::Media::MediaPlaybackStatus_Stopped);

    if (SUCCEEDED(smtc_->get_DisplayUpdater(&updater_)) && updater_) {
      updater_->put_Type(ABI::Windows::Media::MediaPlaybackType_Music);
      updater_->get_MusicProperties(&music_props_);
    }

    HWND target_hwnd = hwnd_;
    auto handler = Microsoft::WRL::Callback<
        ABI::Windows::Foundation::ITypedEventHandler<
            ABI::Windows::Media::SystemMediaTransportControls*,
            ABI::Windows::Media::SystemMediaTransportControlsButtonPressedEventArgs*>>(
        [target_hwnd](
            ABI::Windows::Media::ISystemMediaTransportControls*,
            ABI::Windows::Media::ISystemMediaTransportControlsButtonPressedEventArgs* args)
            -> HRESULT {
          if (args == nullptr) return S_OK;
          ABI::Windows::Media::SystemMediaTransportControlsButton btn =
              ABI::Windows::Media::SystemMediaTransportControlsButton_Play;
          if (SUCCEEDED(args->get_Button(&btn))) {
            WPARAM cmd = 0;
            switch (btn) {
              case ABI::Windows::Media::SystemMediaTransportControlsButton_Play:
                cmd = kCmdPlay;
                break;
              case ABI::Windows::Media::SystemMediaTransportControlsButton_Pause:
                cmd = kCmdPause;
                break;
              case ABI::Windows::Media::SystemMediaTransportControlsButton_Next:
                cmd = kCmdNext;
                break;
              case ABI::Windows::Media::SystemMediaTransportControlsButton_Previous:
                cmd = kCmdPrev;
                break;
              case ABI::Windows::Media::SystemMediaTransportControlsButton_Stop:
                cmd = kCmdStop;
                break;
              default:
                return S_OK;
            }
            PostMessage(target_hwnd, kMsgMediaCmd, cmd, 0);
          }
          return S_OK;
        });

    if (handler && SUCCEEDED(smtc_->add_ButtonPressed(handler.Get(), &smtc_token_))) {
      smtc_token_registered_ = true;
    }
  }

  void ApplyThumbnailBytes(const std::vector<uint8_t>& bytes) {
    if (!updater_ || bytes.empty()) return;

    Microsoft::WRL::ComPtr<IStream> mem_stream;
    mem_stream.Attach(
        SHCreateMemStream(bytes.data(), static_cast<UINT>(bytes.size())));
    if (!mem_stream) return;

    Microsoft::WRL::ComPtr<ABI::Windows::Storage::Streams::IRandomAccessStream> ras;
    if (FAILED(CreateRandomAccessStreamOverStream(
            mem_stream.Get(), BSOS_DEFAULT, IID_PPV_ARGS(&ras))) ||
        !ras) {
      return;
    }

    Microsoft::WRL::Wrappers::HString class_id;
    if (FAILED(class_id.Set(
            RuntimeClass_Windows_Storage_Streams_RandomAccessStreamReference))) {
      return;
    }

    Microsoft::WRL::ComPtr<
        ABI::Windows::Storage::Streams::IRandomAccessStreamReferenceStatics>
        statics;
    if (FAILED(RoGetActivationFactory(class_id.Get(), IID_PPV_ARGS(&statics))) ||
        !statics) {
      return;
    }

    Microsoft::WRL::ComPtr<
        ABI::Windows::Storage::Streams::IRandomAccessStreamReference>
        stream_ref;
    if (SUCCEEDED(statics->CreateFromStream(ras.Get(), &stream_ref)) &&
        stream_ref) {
      updater_->put_Thumbnail(stream_ref.Get());
    }
  }

  void AddTrayIcon() {
    if (hwnd_ == nullptr) return;
    if (tray_added_) {
      Shell_NotifyIconW(NIM_DELETE, &nid_);
      tray_added_ = false;
    }
    nid_ = {};
    nid_.cbSize = sizeof(NOTIFYICONDATAW);
    nid_.hWnd = hwnd_;
    nid_.uID = 101;
    nid_.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
    nid_.uCallbackMessage = kMsgTrayIcon;
    nid_.hIcon = LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
    wcsncpy_s(nid_.szTip, _countof(nid_.szTip), L"Yoin — Hi-Fi Desktop", _TRUNCATE);
    if (Shell_NotifyIconW(NIM_ADD, &nid_) != FALSE) {
      tray_added_ = true;
    }
  }

  void RemoveTrayIcon() {
    if (tray_added_) {
      Shell_NotifyIconW(NIM_DELETE, &nid_);
      tray_added_ = false;
    }
  }

  void UpdateTrayTooltip() {
    if (!tray_added_) return;
    std::wstring tip;
    if (!title_w_.empty() && has_track_) {
      tip = is_playing_ ? L"\x25B6 " : L"\x275A\x275A ";
      tip += title_w_;
      if (!artist_w_.empty()) {
        tip += L" — ";
        tip += artist_w_;
      }
    } else {
      tip = L"Yoin — Hi-Fi Desktop";
    }
    nid_.uFlags = NIF_TIP;
    wcsncpy_s(nid_.szTip, _countof(nid_.szTip), tip.c_str(), _TRUNCATE);
    Shell_NotifyIconW(NIM_MODIFY, &nid_);
  }

  void ShowTrayMenu() {
    if (hwnd_ == nullptr) return;
    HMENU menu = CreatePopupMenu();
    if (!menu) return;

    if (has_track_ && !title_w_.empty()) {
      std::wstring header = title_w_;
      if (!artist_w_.empty()) {
        header += L" — ";
        header += artist_w_;
      }
      if (header.size() > 44) {
        header = header.substr(0, 41) + L"...";
      }
      AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, header.c_str());
      AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    }

    AppendMenuW(menu, MF_STRING, kMenuPlayPauseId,
                is_playing_ ? L"Pause" : L"Play");
    AppendMenuW(menu, MF_STRING | (has_track_ ? 0 : MF_GRAYED), kMenuNextId,
                L"Next Track");
    AppendMenuW(menu, MF_STRING | (has_track_ ? 0 : MF_GRAYED), kMenuPrevId,
                L"Previous Track");
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, kMenuShowId, L"Show Yoin");
    AppendMenuW(menu, MF_STRING, kMenuQuitId, L"Quit Yoin");

    POINT pt{};
    GetCursorPos(&pt);
    SetForegroundWindow(hwnd_);
    const UINT selected = TrackPopupMenu(
        menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY,
        pt.x, pt.y, 0, hwnd_, nullptr);
    PostMessage(hwnd_, WM_NULL, 0, 0);
    DestroyMenu(menu);

    switch (selected) {
      case kMenuPlayPauseId:
        DispatchMediaCommand(kCmdTogglePlayPause);
        break;
      case kMenuNextId:
        DispatchMediaCommand(kCmdNext);
        break;
      case kMenuPrevId:
        DispatchMediaCommand(kCmdPrev);
        break;
      case kMenuShowId:
        ShowAndFocus();
        break;
      case kMenuQuitId:
        RequestQuit();
        break;
      default:
        break;
    }
  }

  void InitTaskbar() {
    if (!taskbar_) {
      if (FAILED(CoCreateInstance(CLSID_TaskbarList, nullptr,
                                  CLSCTX_INPROC_SERVER,
                                  IID_PPV_ARGS(&taskbar_))) ||
          !taskbar_) {
        return;
      }
      if (FAILED(taskbar_->HrInit())) {
        taskbar_.Reset();
        return;
      }
    }

    if (taskbar_buttons_added_ || hwnd_ == nullptr) return;

    THUMBBUTTON btns[3]{};
    btns[0].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    btns[0].iId = kThumbPrevId;
    btns[0].hIcon = icon_prev_;
    btns[0].dwFlags = THBF_ENABLED;
    wcscpy_s(btns[0].szTip, L"Previous");

    btns[1].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    btns[1].iId = kThumbPlayPauseId;
    btns[1].hIcon = is_playing_ ? icon_pause_ : icon_play_;
    btns[1].dwFlags = THBF_ENABLED;
    wcscpy_s(btns[1].szTip, is_playing_ ? L"Pause" : L"Play");

    btns[2].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    btns[2].iId = kThumbNextId;
    btns[2].hIcon = icon_next_;
    btns[2].dwFlags = THBF_ENABLED;
    wcscpy_s(btns[2].szTip, L"Next");

    if (SUCCEEDED(taskbar_->ThumbBarAddButtons(hwnd_, 3, btns))) {
      taskbar_buttons_added_ = true;
    }
  }

  void UpdateThumbBarPlayPause() {
    if (!taskbar_ || !taskbar_buttons_added_ || hwnd_ == nullptr) return;
    THUMBBUTTON btn{};
    btn.dwMask = THB_ICON | THB_TOOLTIP;
    btn.iId = kThumbPlayPauseId;
    btn.hIcon = is_playing_ ? icon_pause_ : icon_play_;
    wcscpy_s(btn.szTip, is_playing_ ? L"Pause" : L"Play");
    taskbar_->ThumbBarUpdateButtons(hwnd_, 1, &btn);
  }

  enum GlyphKind { kGlyphPrev, kGlyphPlay, kGlyphPause, kGlyphNext };

  static HICON BuildGlyphIcon(GlyphKind kind) {
    constexpr int kSize = 24;
    BITMAPV5HEADER bi{};
    bi.bV5Size = sizeof(BITMAPV5HEADER);
    bi.bV5Width = kSize;
    bi.bV5Height = -kSize;
    bi.bV5Planes = 1;
    bi.bV5BitCount = 32;
    bi.bV5Compression = BI_BITFIELDS;
    bi.bV5RedMask = 0x00FF0000;
    bi.bV5GreenMask = 0x0000FF00;
    bi.bV5BlueMask = 0x000000FF;
    bi.bV5AlphaMask = 0xFF000000;

    void* bits = nullptr;
    HDC hdc = GetDC(nullptr);
    HBITMAP color_bmp = CreateDIBSection(
        hdc, reinterpret_cast<BITMAPINFO*>(&bi), DIB_RGB_COLORS, &bits, nullptr, 0);
    ReleaseDC(nullptr, hdc);
    if (!color_bmp || !bits) return nullptr;

    auto* px = static_cast<uint32_t*>(bits);
    const uint32_t white = 0xFFFFFFFF;
    const uint32_t amber = 0xFFFFB33A;

    for (int y = 0; y < kSize; ++y) {
      for (int x = 0; x < kSize; ++x) {
        const float fx = static_cast<float>(x) + 0.5f;
        const float fy = static_cast<float>(y) + 0.5f;
        const float dy = (fy > 12.0f) ? (fy - 12.0f) : (12.0f - fy);
        bool hit = false;
        uint32_t col = white;

        switch (kind) {
          case kGlyphPlay:
            if (fx >= 7.0f && fx <= 18.0f) {
              const float half_h = (18.0f - fx) * (6.8f / 11.0f);
              if (dy <= half_h) {
                hit = true;
                col = amber;
              }
            }
            break;
          case kGlyphPause:
            if (fy >= 5.5f && fy <= 18.5f &&
                ((fx >= 6.5f && fx <= 10.2f) || (fx >= 13.8f && fx <= 17.5f))) {
              hit = true;
              col = amber;
            }
            break;
          case kGlyphPrev:
            if (fy >= 6.0f && fy <= 18.0f && fx >= 5.5f && fx <= 8.0f) {
              hit = true;
            } else if (fx >= 9.0f && fx <= 17.5f) {
              const float half_h = (fx - 9.0f) * (6.0f / 8.5f);
              if (dy <= half_h) hit = true;
            }
            break;
          case kGlyphNext:
            if (fy >= 6.0f && fy <= 18.0f && fx >= 16.0f && fx <= 18.5f) {
              hit = true;
            } else if (fx >= 6.5f && fx <= 15.0f) {
              const float half_h = (15.0f - fx) * (6.0f / 8.5f);
              if (dy <= half_h) hit = true;
            }
            break;
        }
        px[y * kSize + x] = hit ? col : 0x00000000;
      }
    }

    HBITMAP mask_bmp = CreateBitmap(kSize, kSize, 1, 1, nullptr);
    ICONINFO ii{};
    ii.fIcon = TRUE;
    ii.hbmMask = mask_bmp;
    ii.hbmColor = color_bmp;
    HICON icon = CreateIconIndirect(&ii);
    if (mask_bmp) DeleteObject(mask_bmp);
    DeleteObject(color_bmp);
    return icon;
  }

  void CreateGlyphIcons() {
    icon_prev_ = BuildGlyphIcon(kGlyphPrev);
    icon_play_ = BuildGlyphIcon(kGlyphPlay);
    icon_pause_ = BuildGlyphIcon(kGlyphPause);
    icon_next_ = BuildGlyphIcon(kGlyphNext);
  }

  void DestroyGlyphIcons() {
    if (icon_prev_) { DestroyIcon(icon_prev_); icon_prev_ = nullptr; }
    if (icon_play_) { DestroyIcon(icon_play_); icon_play_ = nullptr; }
    if (icon_pause_) { DestroyIcon(icon_pause_); icon_pause_ = nullptr; }
    if (icon_next_) { DestroyIcon(icon_next_); icon_next_ = nullptr; }
  }

  HWND hwnd_ = nullptr;
  CommandCallback on_command_;
  OpenFilesCallback on_open_files_;
  bool initialized_ = false;
  bool close_to_tray_ = true;
  bool really_quit_ = false;
  bool is_playing_ = false;
  bool has_track_ = false;

  std::wstring title_w_;
  std::wstring artist_w_;
  std::wstring album_w_;

  NOTIFYICONDATAW nid_{};
  bool tray_added_ = false;

  UINT taskbar_created_msg_ = 0;
  Microsoft::WRL::ComPtr<ITaskbarList3> taskbar_;
  bool taskbar_buttons_added_ = false;
  HICON icon_prev_ = nullptr;
  HICON icon_play_ = nullptr;
  HICON icon_pause_ = nullptr;
  HICON icon_next_ = nullptr;

  Microsoft::WRL::ComPtr<ABI::Windows::Media::ISystemMediaTransportControls> smtc_;
  Microsoft::WRL::ComPtr<ABI::Windows::Media::ISystemMediaTransportControlsDisplayUpdater> updater_;
  Microsoft::WRL::ComPtr<ABI::Windows::Media::IMusicDisplayProperties> music_props_;
  EventRegistrationToken smtc_token_{};
  bool smtc_token_registered_ = false;
};

}  // namespace yoin