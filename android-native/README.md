# InfoHub Android

用 Android Studio 打開 `android-native/`。專案使用 Kotlin、Jetpack Compose、Media3，最低版本為 Android 8.0（API 26）。使用 JDK 17 或 21 及 Android SDK 36。

此專案可獨立建置。Gradle 會從同一份 Git 工作樹的 [iOS 資源](../ios-native/InfoHub/) 複製頻道圖示、字型、啟動畫面與條款。保留該目錄即可，不需要安裝 Xcode、Node 或 CocoaPods。

## 建置

在本目錄執行下列命令。請先設定 `ANDROID_HOME`，或讓 Android Studio 產生 `local.properties`。

```sh
./gradlew :app:testDebugUnitTest :app:lintDebug :app:assembleDebug :app:assembleDebugAndroidTest
```

Debug 安裝包在 `app/build/outputs/apk/debug/app-debug.apk`，套件名為 `cn.zchengb.infohub.android.debug`。Release 沿用 `cn.zchengb.infohub`，`./gradlew :app:assembleRelease` 產生未簽名安裝包。未設定自動上傳、發佈或舊版 Expo 本機資料遷移。

## 模擬器測試

使用專用的 Android 模擬器。將下方的序號換成 `adb devices` 顯示的測試裝置。確認結果最後一行為 `OK` 並附有通過數。

```sh
export ANDROID_SERIAL=emulator-5556
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb install -r app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
adb shell am instrument -w cn.zchengb.infohub.android.debug.test/androidx.test.runner.AndroidJUnitRunner
```

- [單元測試](app/src/test/java/cn/zchengb/infohub/ContractsTest.kt) 驗證頻道合併、總覽、RSS、資料解析、圖表與 API 契約。
- [互動測試](app/src/androidTest/java/cn/zchengb/infohub/AndroidFlowsTest.kt) 使用本機攔截的測試回應及獨立偏好設定，涵蓋滑動切換、訂閱、帳號隔離、同步及更新提醒。
- [播放器測試](app/src/androidTest/java/cn/zchengb/infohub/PodcastServiceTest.kt) 使用本機生成的靜音資料驗證 MediaSession 播放、定位與進度保存。

一般啟動會使用 [app/build.gradle](app/build.gradle) 中的正式 API。驗證登入、訂閱或同步請使用隔離測試，不在正式帳號上試寫。版本檢查只讀取 `versions.android`。

## 程式入口

- [MainActivity](app/src/main/java/cn/zchengb/infohub/MainActivity.kt) 管理主題、閱讀大小、底部導覽及播放器。
- [Hub](app/src/main/java/cn/zchengb/infohub/Hub.kt) 管理資料載入、快取、訂閱與重新整理。[Account](app/src/main/java/cn/zchengb/infohub/Account.kt) 管理登入、個人設定和版本衝突。登出後保留本機閱讀資料，切換帳號時分開讀取。
- [Discover](app/src/main/java/cn/zchengb/infohub/Discover.kt) 管理頻道與手勢。[Overview](app/src/main/java/cn/zchengb/infohub/Overview.kt) 管理總覽的分組、排序與預覽。
- [Reader](app/src/main/java/cn/zchengb/infohub/Reader.kt) 將 HTTP 跳轉升級至 HTTPS。只提供明文 HTTP 的站點無法在內建閱讀器載入。
