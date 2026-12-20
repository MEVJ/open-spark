#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <string>
#include <thread>
#include <utility>

#include "flutter/generated_plugin_registrant.h"
#include "pdf_reader.h"

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

// Sent when a PDF is ready. Flutter must be answered on the window's thread.
constexpr UINT kPdfReady = WM_APP + 1;

struct PdfAnswer {
  std::unique_ptr<flutter::MethodResult<EncodableValue>> result;
  PdfPages pdf;
};

std::wstring Utf16FromUtf8(const std::string& text) {
  const int length = ::MultiByteToWideChar(
      CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
  std::wstring wide(length, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                        wide.data(), length);
  return wide;
}

void Send(PdfAnswer& answer) {
  if (!answer.pdf.error.empty()) {
    answer.result->Error(answer.pdf.error);
    return;
  }
  EncodableList pages;
  for (auto& page : answer.pdf.pages) {
    pages.push_back(EncodableValue(std::move(page)));
  }
  answer.result->Success(EncodableValue(EncodableMap{
      {EncodableValue("pages"), EncodableValue(std::move(pages))},
      {EncodableValue("count"), EncodableValue(answer.pdf.count)},
  }));
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  RegisterFileChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::RegisterFileChannel() {
  file_channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      flutter_controller_->engine()->messenger(), "open_spark/files",
      &flutter::StandardMethodCodec::GetInstance());
  file_channel_->SetMethodCallHandler([window = GetHandle()](const auto& call,
                                                             auto result) {
    const auto* arguments = std::get_if<EncodableMap>(call.arguments());
    if (call.method_name() != "pdf" || !arguments) {
      result->NotImplemented();
      return;
    }
    auto path = Utf16FromUtf8(
        std::get<std::string>(arguments->at(EncodableValue("path"))));
    const int max_pages =
        std::get<int32_t>(arguments->at(EncodableValue("maxPages")));
    auto answer = std::make_unique<PdfAnswer>();
    answer->result = std::move(result);
    std::thread([window, max_pages, path = std::move(path),
                 answer = std::move(answer)]() mutable {
      answer->pdf = ReadPdf(std::move(path), max_pages);
      if (::PostMessage(window, kPdfReady, 0,
                        reinterpret_cast<LPARAM>(answer.get()))) {
        answer.release();
      }
    }).detach();
  });
}

void FlutterWindow::OnDestroy() {
  file_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == kPdfReady) {
    std::unique_ptr<PdfAnswer> answer(reinterpret_cast<PdfAnswer*>(lparam));
    if (flutter_controller_) {
      Send(*answer);
    }
    return 0;
  }
  if (message == WM_GETMINMAXINFO) {
    const double scale = ::GetDpiForWindow(hwnd) / 96.0;
    auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
    info->ptMinTrackSize = {static_cast<LONG>(760 * scale),
                            static_cast<LONG>(520 * scale)};
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
