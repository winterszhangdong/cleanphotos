.PHONY: build debug release clean test unit-test android-test lint install install-release uninstall deps logcat clear-data run-ios run-ios-release android-debug android-release android-install android-install-release ios-install ios-install-release ios-device ios-install-sim ios-install-sim-release ios-simulator ios-reset-purchase verify-similar help

# 真机 UDID。不设就用当前连上的那一台；连着多台时必须指定。
IOS_DEVICE ?=

# 名字或 UDID。安装命令默认使用唯一已开机的模拟器，否则尝试 iPhone 17。
IOS_SIMULATOR ?=

# 默认目标
help: ## 显示帮助信息
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-26s\033[0m %s\n", $$1, $$2}'

# ============ 构建 ============

build: android-debug ## 同 android-debug
debug: android-debug ## 同 android-debug

android-debug: ## 构建 debug APK
	./gradlew assembleDebug

release: android-release ## 同 android-release

android-release: ## 构建 release APK
	./gradlew assembleRelease

clean: ## 清理构建产物
	./gradlew clean

# ============ 测试 ============

test: unit-test ## 运行所有本地测试

unit-test: ## 运行单元测试
	./gradlew testDebugUnitTest

android-test: ## 运行 instrumentation 测试（需要连接设备/模拟器）
	./gradlew connectedDebugAndroidTest

verify-similar: ## 相似对比下滑：单测后在模拟器上走完（多台时用 ANDROID_SERIAL= 指定）
	./gradlew :app:testDebugUnitTest --tests com.winters.cleanphotos.feature.similar.SimilarViewModelTest --tests com.winters.cleanphotos.feature.similar.SimilarCompareSessionTest :app:assembleDebug
	scripts/verify-similar-compare.sh app/build/outputs/apk/debug/app-debug.apk

# ============ 代码质量 ============

lint: ## 运行 Android Lint 检查
	./gradlew lint

# ============ 安装/卸载 ============

install: android-install ## 同 android-install
install-release: android-install-release ## 同 android-install-release

android-install: ## 安装 debug APK 到连接的设备
	./gradlew installDebug

android-install-release: ## 安装 release APK。多台时在终端里选，也可 ANDROID_SERIAL=序列号（判断动效以它为准，debug 包会明显更卡）
	python3 scripts/install_android_release.py $(if $(SERIAL),$(SERIAL),$(ANDROID_SERIAL))

uninstall: ## 从设备卸载应用
	adb uninstall com.winters.cleanphotos

# ============ 依赖 ============

deps: ## 查看项目依赖树
	./gradlew :app:dependencies --configuration debugRuntimeClasspath

# ============ 实用工具 ============

logcat: ## 查看应用日志
	adb logcat --pid=$$(adb shell pidof -s com.winters.cleanphotos)

clear-data: ## 清除应用数据（含 DataStore）
	adb shell pm clear com.winters.cleanphotos

# ============ iOS 实机 ============

# Debug 或 Release。ios-install / ios-install-release 各自指定，不要在命令行改这个。
IOS_CONFIG ?= Debug

# project.yml 没变就别跑 xcodegen。它会改写 xcodeproj 的时间戳，命令行增量编译会整包重来。
XCODEGEN_IF_NEEDED = if [ ! -f ios/CleanPhotos.xcodeproj/project.pbxproj ] || [ ios/project.yml -nt ios/CleanPhotos.xcodeproj/project.pbxproj ]; then ( cd ios && xcodegen generate ); fi

# 命令行编译不写索引、不生成 dSYM。优化等级仍由 -configuration 决定。用 Xcode 打开工程时索引还在。
XCODE_LOCAL_BUILD_SETTINGS = COMPILER_INDEX_STORE_ENABLE=NO DEBUG_INFORMATION_FORMAT=dwarf

run-ios: ios-install ## 同 ios-install
run-ios-release: ios-install-release ## 同 ios-install-release

ios-install: IOS_CONFIG = Debug
ios-install: ios-device ## 编译 debug，装到已连接的 iPhone 并打开（保留本机数据）

ios-install-release: IOS_CONFIG = Release
ios-install-release: ios-device ## 编译 release，装到已连接的 iPhone 并打开（保留本机数据；判断动效以它为准）

ios-reset-purchase: export IOS_DEVICE := $(IOS_DEVICE)
ios-reset-purchase: export IOS_SIMULATOR := $(IOS_SIMULATOR)
ios-reset-purchase: ## 清除 iOS 本地 StoreKit 买断测试交易（保留免费额度，支持 IOS_DEVICE= 或 IOS_SIMULATOR=）
	@set -euo pipefail; \
	command -v xcodegen >/dev/null || { echo "缺少 xcodegen，先 brew install xcodegen"; exit 1; }; \
	device="$$IOS_DEVICE"; simulator="$$IOS_SIMULATOR"; \
	if [ -n "$$simulator" ]; then \
	  test -z "$$device" || { echo "请只指定 IOS_DEVICE 或 IOS_SIMULATOR"; exit 1; }; \
	  udid=$$(xcrun simctl list devices available -j | /usr/bin/jq -r --arg sim "$$simulator" \
	    '[.devices[][] | select(.udid == $$sim or .name == $$sim)] | if length == 1 then .[0].udid else error("找不到唯一的模拟器，请用 IOS_SIMULATOR=UDID 指定") end'); \
	  destination="platform=iOS Simulator,id=$$udid"; \
	else \
	  if [ -z "$$device" ]; then \
	    device=$$(xcrun devicectl list devices --quiet --json-output - | /usr/bin/jq -r \
	      '[.result.devices[] | select((.properties.hardware.reality // .hardwareProperties.reality) == "physical")] \
	      | map(select((.properties.connection.state // .connectionProperties.state) == "connected")) as $$connected \
	      | if $$connected == [] then . else $$connected end \
	      | if length == 1 then (.[0].properties.hardware.udid // .[0].hardwareProperties.udid) else error("请连接并解锁一台 iPhone，或用 IOS_DEVICE=UDID 指定") end'); \
	  fi; \
	  test -f ios/Secrets.xcconfig || { echo "缺少 ios/Secrets.xcconfig（真机签名用的 Team）"; exit 1; }; \
	  destination="platform=iOS,id=$$device"; \
	fi; \
	$(XCODEGEN_IF_NEEDED); \
	( cd ios && \
	  TEST_RUNNER_CP_RESET_LOCAL_PURCHASE=1 xcodebuild -project CleanPhotos.xcodeproj -scheme CleanPhotos \
	  -configuration Debug -destination "$$destination" -derivedDataPath build/reset-purchase \
	  -parallel-testing-enabled NO -allowProvisioningUpdates \
	  $(XCODE_LOCAL_BUILD_SETTINGS) \
	  -only-testing:CleanPhotosUITests/UnlockFlowUITests/testResetLocalPurchase test )

# 配方写给 macOS 自带的 GNU Make 3.81 和 /bin/sh（bash 3.2）：
# - 反斜杠续行里的 heredoc 正文不在同一次 shell 里，嵌 Python 会报 unexpected EOF。Python 放进 ios/scripts/ 下的单独脚本。
# - 变量紧挨全角标点时写成 $${name}，否则全角字符会被吃进变量名，set -u 报 unbound variable。
ios-device:
	@set -euo pipefail; \
	command -v xcodegen >/dev/null || { echo "缺少 xcodegen，先 brew install xcodegen"; exit 1; }; \
	$(XCODEGEN_IF_NEEDED); \
	test -f ios/Secrets.xcconfig || { echo "缺少 ios/Secrets.xcconfig（真机签名用的 Team）"; exit 1; }; \
	device='$(IOS_DEVICE)'; \
	if [ -z "$$device" ]; then \
	  list=$$(mktemp); \
	  xcrun devicectl list devices --json-output "$$list" >/dev/null; \
	  pick=$$(python3 ios/scripts/pick-iphone.py "$$list") || exit 1; \
	  rm -f "$$list"; \
	  device=$${pick%%$$'\t'*}; \
	  name=$${pick#*$$'\t'}; \
	  echo "装到 $${name}（$(IOS_CONFIG)）"; \
	else \
	  echo "装到 $${device}（$(IOS_CONFIG)）"; \
	fi; \
	xcrun devicectl device info ddiServices --device "$$device" --timeout 30 >/dev/null; \
	( cd ios && xcodebuild -project CleanPhotos.xcodeproj -scheme CleanPhotos \
	  -configuration $(IOS_CONFIG) \
	  -destination "platform=iOS,id=$$device" \
	  -derivedDataPath build/device \
	  -allowProvisioningUpdates \
	  $(XCODE_LOCAL_BUILD_SETTINGS) \
	  build ); \
	xcrun devicectl device install app --device "$$device" \
	  ios/build/device/Build/Products/$(IOS_CONFIG)-iphoneos/CleanPhotos.app; \
	xcrun devicectl device process launch --device "$$device" \
	  --terminate-existing com.winters.cleanphotos

# ============ iOS 模拟器 ============

ios-install-sim: IOS_CONFIG = Debug
ios-install-sim: ios-simulator ## 编译 debug，装到模拟器并打开（保留模拟器里的数据）

ios-install-sim-release: IOS_CONFIG = Release
ios-install-sim-release: ios-simulator ## 编译 release，装到模拟器并打开（保留模拟器里的数据）

ios-simulator:
	@set -euo pipefail; \
	command -v xcodegen >/dev/null || { echo "缺少 xcodegen，先 brew install xcodegen"; exit 1; }; \
	$(XCODEGEN_IF_NEEDED); \
	list=$$(mktemp); \
	xcrun simctl list devices available -j > "$$list"; \
	pick=$$(python3 ios/scripts/pick-simulator.py "$$list" "$(IOS_SIMULATOR)") || { rm -f "$$list"; exit 1; }; \
	rm -f "$$list"; \
	udid=$${pick%%$$'\t'*}; \
	rest=$${pick#*$$'\t'}; \
	name=$${rest%%$$'\t'*}; \
	state=$${rest#*$$'\t'}; \
	echo "装到 $${name}（$(IOS_CONFIG)）"; \
	if [ "$$state" != "Booted" ]; then \
	  xcrun simctl boot "$$udid"; \
	  xcrun simctl bootstatus "$$udid" -b >/dev/null; \
	fi; \
	( cd ios && xcodebuild -project CleanPhotos.xcodeproj -scheme CleanPhotos \
	  -configuration $(IOS_CONFIG) \
	  -destination "platform=iOS Simulator,id=$$udid" \
	  -derivedDataPath build/simulator \
	  $(XCODE_LOCAL_BUILD_SETTINGS) \
	  build ); \
	xcrun simctl install "$$udid" \
	  ios/build/simulator/Build/Products/$(IOS_CONFIG)-iphonesimulator/CleanPhotos.app; \
	open -a Simulator; \
	xcrun simctl terminate "$$udid" com.winters.cleanphotos >/dev/null 2>&1 || true; \
	xcrun simctl launch "$$udid" com.winters.cleanphotos
