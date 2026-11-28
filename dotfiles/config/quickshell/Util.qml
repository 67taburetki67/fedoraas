pragma Singleton
import QtQuick

QtObject {
  // абсолютный путь в безопасный file:// URL: пробелы, #, ?, % и кириллица в именах файлов не ломают загрузку
  function fileUrl(path) {
    if (!path) return "";
    return "file://" + String(path).split("/").map(encodeURIComponent).join("/");
  }
}
