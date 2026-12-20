#ifndef RUNNER_PDF_READER_H_
#define RUNNER_PDF_READER_H_

#include <cstdint>
#include <string>
#include <vector>

struct PdfPages {
  // One JPEG for each page.
  std::vector<std::vector<uint8_t>> pages;
  // All pages in the file, also those beyond the limit.
  int count = 0;
  // Empty if it worked, otherwise "locked" or "unreadable".
  std::string error;
};

// Renders pages with the PDF reader built into Windows. It blocks, so it must
// not run on the window's thread.
PdfPages ReadPdf(std::wstring path, int max_pages);

#endif  // RUNNER_PDF_READER_H_
