#include "pdf_reader.h"

#include <windows.h>

#include <winrt/Windows.Data.Pdf.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Storage.h>

#include <algorithm>
#include <cmath>

namespace {

constexpr double kLongestSide = 1536;

void Read(const std::wstring& path, int max_pages, PdfPages& result) {
  using winrt::Windows::Data::Pdf::PdfDocument;
  using winrt::Windows::Data::Pdf::PdfPageRenderOptions;
  using winrt::Windows::Graphics::Imaging::BitmapEncoder;
  using winrt::Windows::Storage::StorageFile;
  using winrt::Windows::Storage::Streams::DataReader;
  using winrt::Windows::Storage::Streams::InMemoryRandomAccessStream;

  const auto file = StorageFile::GetFileFromPathAsync(path).get();
  const auto pdf = PdfDocument::LoadFromFileAsync(file).get();
  result.count = static_cast<int>(pdf.PageCount());
  const int pages = std::min(result.count, max_pages);
  for (int i = 0; i < pages; i++) {
    const auto page = pdf.GetPage(static_cast<uint32_t>(i));
    const double width = page.Size().Width;
    const double height = page.Size().Height;
    const double scale = kLongestSide / std::max(width, height);
    PdfPageRenderOptions options;
    options.DestinationWidth(
        static_cast<uint32_t>(std::max(1.0, std::round(width * scale))));
    options.DestinationHeight(
        static_cast<uint32_t>(std::max(1.0, std::round(height * scale))));
    options.BitmapEncoderId(BitmapEncoder::JpegEncoderId());
    InMemoryRandomAccessStream stream;
    page.RenderToStreamAsync(stream, options).get();

    const auto size = static_cast<uint32_t>(stream.Size());
    DataReader reader(stream.GetInputStreamAt(0));
    reader.LoadAsync(size).get();
    std::vector<uint8_t> bytes(size);
    reader.ReadBytes(bytes);
    result.pages.push_back(std::move(bytes));
  }
}

}  // namespace

PdfPages ReadPdf(std::wstring path, int max_pages) {
  // Windows only accepts backslashes here.
  std::replace(path.begin(), path.end(), L'/', L'\\');
  PdfPages result;
  winrt::init_apartment();
  try {
    Read(path, max_pages, result);
  } catch (const winrt::hresult_error& e) {
    const bool locked = e.code() == HRESULT_FROM_WIN32(ERROR_WRONG_PASSWORD);
    result.error = locked ? "locked" : "unreadable";
  } catch (...) {
    result.error = "unreadable";
  }
  winrt::uninit_apartment();
  return result;
}
