#include "shell_ops.h"

// windows.h comes first: the shell headers depend on its types.
#include <windows.h>

#include <shellapi.h>
#include <shlobj.h>

bool OpenPath(const std::wstring& path) {
  // ShellExecuteW returns > 32 on success and handles files, folders and URLs
  // alike. Better than `explorer <path>`, which returns 1 even when it worked
  // and leaves no way to tell failure apart, and than `cmd /c start`, where
  // quotes and & in the path become a minefield.
  const auto result = reinterpret_cast<INT_PTR>(::ShellExecuteW(
      nullptr, L"open", path.c_str(), nullptr, nullptr, SW_SHOWNORMAL));
  return result > 32;
}

bool RevealPath(const std::wstring& path) {
  PIDLIST_ABSOLUTE item = ::ILCreateFromPathW(path.c_str());
  if (item == nullptr) {
    return false;
  }
  const HRESULT hr = ::SHOpenFolderAndSelectItems(item, 0, nullptr, 0);
  ::ILFree(item);
  return SUCCEEDED(hr);
}

void RefreshFileAssociations() {
  ::SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, nullptr, nullptr);
}
