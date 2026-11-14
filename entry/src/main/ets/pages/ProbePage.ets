import probe from 'libtransprobe.so';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { TapSdkBridge, SdkCall } from '../probe/TapSdkBridge';
import { TapAuthFlow, TapAuthView } from '../probe/TapAuthFlow';
import { TapLoginFlow } from '../probe/TapLoginFlow';
import { common } from '@kit.AbilityKit';
import { picker, fileIo } from '@kit.CoreFileKit';
import { originalApkReady, existingApkCompatible, importOriginalApk } from '../probe/OriginalApk';
import { APK_PROFILE_ID } from '../probe/ApkProfile';
import { GameAssistant, AssistantActions, EMPTY_ASSISTANT_ACTIONS } from './GameAssistant';
import window from '@ohos.window';
import display from '@ohos.display';
import image from '@ohos.multimedia.image';

/*
 * The documented way to learn a surface id is to override the controller's lifecycle methods.
 * Assigning them is rejected by ArkTS, and getXComponentSurfaceId() is empty during onLoad, so a
 * subclass is the only reliable route.
 */
class ReaSurfaceController extends XComponentController {
  onReady: (surfaceId: string) => void = () => {};

  onSurfaceCreated(surfaceId: string): void {
    this.onReady(surfaceId);
  }

  onSurfaceChanged(surfaceId: string, rect: SurfaceRect): void {
  }

  onSurfaceDestroyed(surfaceId: string): void {
    probe.clearSurface(surfaceId);
  }
}

@CustomDialog
struct ReaNativePopup {
  controller?: CustomDialogController;
  title: string = '';
  message: string = '';
  buttons: string[] = [];
  select: (index: number) => void = (_: number): void => {};

  build() {
    Column({ space: 16 }) {
      Text(this.title).fontSize(22).fontColor('#111111').fontWeight(FontWeight.Medium).width('100%')
      Scroll() { Text(this.message).fontSize(16).fontColor('#333333').width('100%') }
        .constraintSize({ maxHeight: 280 }).width('100%')
      Row({ space: 10 }) {
        ForEach(this.buttons, (label: string, index: number) => {
          Button(label).fontColor('#0A59F7').backgroundColor(Color.Transparent).onClick(() => {
            this.select(index); this.controller?.close();
          })
        })
      }.width('100%').justifyContent(FlexAlign.End)
    }.padding(24).width(420).constraintSize({ maxWidth: '88%' }).backgroundColor('#F5F5F5').borderRadius(20)
  }
}

interface UnityNativeDialogState {
  revision: number; session: number; visible: boolean; cancelable: boolean;
  kind: number; title: string; message: string; buttons: string[];
}

interface UnityKeyboardState {
  revision: number; session: number; visible: boolean; secure: boolean; multiline: boolean;
  type: number; limit: number; start: number; length: number; text: string; hint: string;
}

@Entry
@Component
struct ProbePage {
  @State report: string = AppStorage.get<string>('probeReport') ?? 'probe did not run';
  @State unityReport: string = '';
  @State surfaceState: string = 'waiting for surface';
  private controller: ReaSurfaceController = new ReaSurfaceController();
  @State started: boolean = false;
  private keyboardTimer: number = -1;
  private keyboardRevision: number = 0;
  private exitInProgress: boolean = false;
  private nativeDialogRevision: number = 0;
  private nativeDialogController?: CustomDialogController;
  private nativeDialogVisible: boolean = false;

  private pollNativeDialog(): void {
    const state = probe.dialogState(this.nativeDialogRevision) as UnityNativeDialogState | null;
    if (!state) return;
    this.nativeDialogRevision = state.revision;
    this.nativeDialogController?.close();
    this.nativeDialogVisible = state.visible;
    if (!state.visible) return;
    this.nativeDialogController = new CustomDialogController({
      builder: ReaNativePopup({ title: state.title, message: state.message, buttons: state.buttons,
        select: (index: number): void => {
          probe.dialogReply(state.session, index); this.nativeDialogVisible = false;
        }
      }),
      autoCancel: state.cancelable,
      cancel: (): void => { probe.dialogReply(state.session, -1); this.nativeDialogVisible = false; },
      alignment: DialogAlignment.Center,
      customStyle: true
    });
    this.nativeDialogController.open();
  }
  private keyboardSession: number = 0;
  private keyboardController: TextInputController = new TextInputController();
  @State keyboardVisible: boolean = false;
  @State keyboardText: string = '';
  @State keyboardHint: string = '';
  @State keyboardSecure: boolean = false;
  @State keyboardLimit: number = 65535;
  private keyboardStart: number = 0;
  private keyboardLength: number = 0;

  private pollKeyboard(): void {
    if (!this.exitInProgress && probe.exitRequested()) {
      this.exitInProgress = true;
      // Honor the original game's own quit request (including the 321 ending).
      // Close our UIAbility before ending our process, so reopening is a fresh boot.
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      context.terminateSelf().then((): void => { probe.finishRequestedExit(); }).catch((): void => { probe.finishRequestedExit(); });
      return;
    }
    this.pollNativeDialog();
    const state = probe.keyboardState(this.keyboardRevision) as UnityKeyboardState | null;
    if (!state) return;
    const opening: boolean = state.visible && (!this.keyboardVisible || this.keyboardSession !== state.session);
    this.keyboardRevision = state.revision; this.keyboardSession = state.session;
    this.keyboardText = state.text; this.keyboardHint = state.hint; this.keyboardSecure = state.secure;
    this.keyboardLimit = state.limit > 0 ? state.limit : 65535;
    this.keyboardStart = state.start; this.keyboardLength = state.length; this.keyboardVisible = state.visible;
    if (opening) {
      setTimeout(() => {
        this.getUIContext().getFocusController().requestFocus('reaUnityIme');
        this.keyboardController.setTextSelection(state.start, state.start + state.length);
      }, 50);
    }
  }

  private replyKeyboard(status: number): void {
    probe.keyboardReply(this.keyboardSession, this.keyboardText, this.keyboardStart, this.keyboardLength, status);
    if (status !== 0) { this.keyboardVisible = false; this.keyboardController.stopEditing(); }
  }

  onBackPress(): boolean {
    if (this.assistantVisible) { this.closeAssistant(); return true; }
    if (this.nativeDialogVisible) return true;
    if (this.keyboardVisible) { this.replyKeyboard(2); return true; }
    // Game mode: once the engine is running, swallow the back gesture. In landscape the system
    // back swipe sits right where chart notes are tapped, and an accidental exit loses the run.
    // Exiting is still possible through the game's own quit request, which this page honours.
    if (this.started && this.backGuardOn) return true;
    return false;
  }
  private surfaceBound: boolean = false;
  private sdk: TapSdkBridge = new TapSdkBridge();
  private auth: TapAuthFlow = new TapAuthFlow(this.sdk);
  private account: TapLoginFlow = new TapLoginFlow(this.sdk, this.auth);
  private activeAuth: string = 'anti';
  @State sdkTitle: string = 'TapTap 认证';
  @State sdkStatus: string = '';
  @State authVisible: boolean = false;
  @State authQr: string = '';
  @State authBusy: boolean = false;
  @State resourcesReady: boolean = false;
  @State importBusy: boolean = false;
  @State importStatus: string = '首次使用需要导入 Phigros ' + APK_PROFILE_ID + ' Android 原包。';
  @State importFailed: boolean = false;

  // ---- game assistant (in-game overlay) ----
  // No gesture opens this panel on purpose: edge swipes / two-finger holds belong to the system
  // (back gesture, 识屏, knuckle screenshot & screen record). Only the top-right handle does.
  @State assistantVisible: boolean = false;
  @State gameModeOn: boolean = true;
  @State backGuardOn: boolean = true;
  @State lockRefresh: number = 0;
  @State panelBrightness: number = 0.8;
  @State refreshRate: number = 0;
  @State assistantStatus: string = '';
  private assistantActions: AssistantActions = EMPTY_ASSISTANT_ACTIONS;
  private refreshTimer: number = -1;

  aboutToAppear(): void {
    this.keyboardTimer = setInterval(() => this.pollKeyboard(), 32);
    // Live refresh-rate readout for the panel. The lock itself is applied in ProbeAbility's
    // 2 s network tick, which reports either the real rate or the locked one to the engine.
    this.refreshTimer = setInterval(() => {
      try { this.refreshRate = display.getDefaultDisplaySync().refreshRate; } catch (_) { }
    }, 2000);
    try { this.refreshRate = display.getDefaultDisplaySync().refreshRate; } catch (_) { }
    this.assistantActions = {
      close: (): void => this.closeAssistant(),
      reapplyWindow: (): void => this.reapplyImmersive(),
      screenshot: (): void => this.takeScreenshot(),
      quit: (): void => this.quitGame(),
      cycleRefresh: (): void => this.cycleRefreshLock(),
      cycleBrightness: (): void => this.cycleBrightness()
    };
    this.resourcesReady = originalApkReady();
    if (!this.resourcesReady) {
      this.importBusy = true;
      existingApkCompatible().then((ready: boolean) => {
        this.resourcesReady = ready; this.importBusy = false;
        if (ready) this.startUnity();
      });
    }
    this.sdk.onCall = (call: SdkCall) => {
      if (call.command.service === 'TDSLoginService') this.account.handle(call); else this.auth.handle(call);
    };
    this.auth.onView = (view: TapAuthView) => {
      this.activeAuth = 'anti'; this.sdkTitle = 'TapTap 认证';
      this.authVisible = view.visible; this.sdkStatus = view.message; this.authQr = view.qr; this.authBusy = view.busy;
    };
    this.account.onView = (view: TapAuthView) => {
      this.activeAuth = 'login'; this.sdkTitle = 'TapTap 账号登录';
      this.authVisible = view.visible; this.sdkStatus = view.message; this.authQr = view.qr; this.authBusy = view.busy;
    };
    this.sdk.start();
    this.controller.onReady = (surfaceId: string) => {
      this.surfaceState = 'surface id ' + surfaceId;
      // Native callbacks normally published the real window already. Do not
      // replace it with a second wrapper for the same SurfaceId.
      if (!probe.nativeSurfaceAvailable()) probe.setSurface(surfaceId);
      this.surfaceBound = probe.nativeSurfaceAvailable();
      this.startUnity();
    };
  }

  aboutToDisappear(): void {
    if (this.keyboardTimer >= 0) clearInterval(this.keyboardTimer);
    this.nativeDialogController?.close();
    if (this.keyboardVisible) this.replyKeyboard(2);
    this.sdk.stop(); this.auth.stop(); this.account.stop();
  }

  private async chooseOriginalApk(): Promise<void> {
    if (this.importBusy) return;
    this.importBusy = true;
    this.importFailed = false;
    this.importStatus = '请选择 Phigros ' + APK_PROFILE_ID + ' 的完整 Android APK。';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const documents = new picker.DocumentViewPicker(context);
      const files: string[] = await documents.select({ maxSelectNumber: 1, fileSuffixFilters: ['Android 原包|.apk'] });
      if (files.length === 0) return;
      await importOriginalApk(files[0], (message: string) => { this.importStatus = message; });
      this.resourcesReady = true;
      this.startUnity();
    } catch (error) {
      this.importFailed = true;
      this.importStatus = error instanceof Error ? error.message : '未能导入资源，请检查文件和剩余存储空间后重试。';
    } finally { this.importBusy = false; }
  }

  private openAuthorization(): void {
    const address: string = this.activeAuth === 'login' ? this.account.authorizationUrl() : this.auth.authorizationUrl();
    if (address.length === 0) return;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    context.openLink(address).catch(() => {
      this.sdkStatus = '系统未能打开授权页面，请用手机上的 TapTap 扫描二维码。';
    });
  }

  private runAbiTest(): boolean {
    try {
      const report: string = probe.abitest();
      for (const line of report.split('\n')) {
        if (line.length > 0) {
          hilog.info(0x0000, 'TransAbi', '%{public}s', line);
        }
      }
      return report.includes('ABI_SELFTEST PASS');
    } catch (error) {
      hilog.error(0x0000, 'TransAbi', 'ABI_SELFTEST_THREW %{public}s', JSON.stringify(error));
      return false;
    }
  }

  private startUnity(): void {
    if (this.started || !this.resourcesReady || !this.surfaceBound) {
      return;
    }
    this.started = true;
    if (!this.runAbiTest()) {
      this.unityReport = '兼容性检查未通过，已停止启动原引擎。请查看 TransAbi 日志。';
      return;
    }
    this.unityReport = 'running Unity bootstrap...';
    try {
      const result: string = probe.traced();
      this.unityReport = result.includes('PREFS_DISK_SELFTEST FAIL') || result.includes('JNI_PREFERENCES_CONTRACT FAIL') ?
        '兼容性检查未通过：保存层检查失败，已停止启动游戏，防止进度丢失。' : result;
      hilog.info(0x0000, 'TransProbe', 'GAME_MODE engine started; back gesture suppressed until exit request');
    } catch (error) {
      this.unityReport = 'unity threw: ' + JSON.stringify(error);
    }
  }

  private async currentWindow(): Promise<window.Window | undefined> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      return await window.getLastWindow(context);
    } catch (error) {
      hilog.warn(0x0000, 'TransProbe', 'ASSISTANT_WINDOW failed %{public}s', JSON.stringify(error));
      return undefined;
    }
  }

  private openAssistant(): void {
    if (this.assistantVisible) return;
    this.assistantVisible = true;
    this.assistantStatus = '';
    // Pause the engine while the panel is up, so panel taps can never land on a chart note.
    try { probe.setAppForeground(false); } catch (_) { }
    hilog.info(0x0000, 'TransProbe', 'ASSISTANT opened');
  }

  private closeAssistant(): void {
    if (!this.assistantVisible) return;
    this.assistantVisible = false;
    try { probe.setAppForeground(true); } catch (_) { }
    hilog.info(0x0000, 'TransProbe', 'ASSISTANT closed');
  }

  /** Re-assert the immersive window policy, and honour the game-mode switch for keep-awake. */
  private reapplyImmersive(): void {
    this.currentWindow().then(async (mainWindow: window.Window | undefined) => {
      if (!mainWindow) { this.assistantStatus = '拿不到窗口，无法重新应用'; return; }
      try {
        await mainWindow.setWindowLayoutFullScreen(true);
        await mainWindow.setWindowSystemBarEnable([]);
        await mainWindow.setWindowKeepScreenOn(this.gameModeOn);
        await mainWindow.setPreferredOrientation(window.Orientation.LANDSCAPE);
        this.assistantStatus = '沉浸式已重新应用';
        hilog.info(0x0000, 'TransProbe', 'ASSISTANT immersive reapplied keepAwake=%{public}d', this.gameModeOn ? 1 : 0);
      } catch (error) {
        this.assistantStatus = '重新应用失败';
        hilog.warn(0x0000, 'TransProbe', 'ASSISTANT_REAPPLY failed %{public}s', JSON.stringify(error));
      }
    });
  }

  private applyBrightness(value: number): void {
    this.currentWindow().then(async (mainWindow: window.Window | undefined) => {
      if (!mainWindow) { this.assistantStatus = '拿不到窗口，无法调亮度'; return; }
      try {
        await mainWindow.setWindowBrightness(value);
        this.assistantStatus = '亮度锁定 ' + Math.round(value * 100) + '%';
        hilog.info(0x0000, 'TransProbe', 'ASSISTANT brightness %{public}d', Math.round(value * 100));
      } catch (error) {
        this.assistantStatus = '设置亮度失败';
        hilog.warn(0x0000, 'TransProbe', 'ASSISTANT_BRIGHTNESS failed %{public}s', JSON.stringify(error));
      }
    });
  }

  /** Snapshot our own window and keep the PNG in the app sandbox (no extra permissions needed). */
  private takeScreenshot(): void {
    this.currentWindow().then(async (mainWindow: window.Window | undefined) => {
      if (!mainWindow) { this.assistantStatus = '拿不到窗口，无法截图'; return; }
      try {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const shot = await mainWindow.snapshot();
        const packer = image.createImagePacker();
        const buffer = await packer.packing(shot, { format: 'image/png', quality: 100 });
        const dir = context.filesDir + '/screenshots';
        try { fileIo.mkdirSync(dir); } catch (_) { }
        const path = dir + '/shot-' + Date.now() + '.png';
        const file = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE);
        fileIo.writeSync(file.fd, buffer);
        fileIo.closeSync(file);
        this.assistantStatus = '已保存 screenshots/' + path.substring(path.lastIndexOf('/') + 1);
        hilog.info(0x0000, 'TransProbe', 'ASSISTANT screenshot saved');
      } catch (error) {
        this.assistantStatus = '截图失败';
        hilog.error(0x0000, 'TransProbe', 'ASSISTANT_SCREENSHOT failed %{public}s', JSON.stringify(error));
      }
    });
  }

  private quitGame(): void {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      context.terminateSelf().catch((): void => { });
    } catch (_) { }
  }

  /**
   * Refresh-rate lock. HarmonyOS exposes no public API to change the display refresh rate, so the
   * lock works on the value the engine is told about (Unity's Display.getRefreshRate(), which many
   * games use as their frame-rate ceiling) and keeps the panel's readout honest by showing the real
   * rate next to the locked one. Cycle: 跟随系统 → 120 → 60 → 跟随系统.
   */
  private cycleRefreshLock(): void {
    const levels: number[] = [0, 120, 60];
    const next: number = levels[(levels.indexOf(this.lockRefresh) + 1) % levels.length];
    this.lockRefresh = next;
    AppStorage.setOrCreate<number>('reaRefreshLock', next);
    try { probe.setDisplayRefreshRate(next > 0 ? next : this.refreshRate); } catch (_) { }
    this.assistantStatus = next > 0
      ? '已向引擎上报 ' + next + ' Hz（系统实际 ' + this.refreshRate.toFixed(0) + ' Hz，刷新率档位仍由系统"高"保证）'
      : '刷新率跟随系统（当前 ' + this.refreshRate.toFixed(0) + ' Hz）';
    hilog.info(0x0000, 'TransProbe', 'ASSISTANT refresh lock %{public}d', next);
  }

  private cycleBrightness(): void {
    const levels: number[] = [0.3, 0.5, 0.7, 1.0];
    let next: number = 0.3;
    for (const level of levels) {
      if (level > this.panelBrightness + 0.01) { next = level; break; }
    }
    this.panelBrightness = next;
    this.applyBrightness(next);
  }

  private routeTouch(event: TouchEvent): void {
    if (probe.nativeTouchAvailable()) return;
    const action: number = event.type === TouchType.Down ? 0 : event.type === TouchType.Up ? 1 :
      event.type === TouchType.Cancel ? 3 : 2;
    for (const point of event.changedTouches) {
      probe.touch(action, point.id, this.getUIContext().vp2px(point.x), this.getUIContext().vp2px(point.y), event.timestamp);
    }
  }

  build() {
    Stack() {
      // The engine renders into this surface. Its id reaches the native layer first, because
      // ANativeWindow_fromSurface must already answer when the engine starts.
      XComponent({
        id: 'reaSurface',
        type: XComponentType.SURFACE,
        libraryname: 'transprobe',
        controller: this.controller
      })
        .width('100%')
        .height('100%')
        .onLoad(() => {
          if (probe.nativeSurfaceAvailable()) { this.surfaceBound = true; this.startUnity(); }
        })
        .onTouch((event: TouchEvent) => this.routeTouch(event))

      // Game assistant entry point: a single handle in the TOP-RIGHT corner. No gesture layer on
      // purpose — edge swipes, two-finger holds and knuckles must all reach the system untouched
      // (back gesture, 识屏, knuckle screenshot / screen record).
      if (!this.assistantVisible && this.started) {
        Row() {
          Text('≡')
            .fontSize(15)
            .fontColor('#DDE7F5')
            .textAlign(TextAlign.Center)
            .width(30)
            .height(30)
            .borderRadius(15)
            .backgroundColor('#33000000')
            .opacity(0.3)
            .onClick(() => this.openAssistant())
        }
        .width('100%')
        .height('100%')
        .padding({ right: 6, top: 6 })
        .justifyContent(FlexAlign.End)
        .alignItems(VerticalAlign.Top)
        // The row spans the whole screen so the handle can sit in the corner; without this the
        // empty area would eat every tap and the game would look frozen. Transparent lets touches
        // fall through to the engine surface while the handle itself still receives its click.
        .hitTestBehavior(HitTestMode.Transparent)
      }

      if (this.keyboardVisible) {
        Column({ space: 10 }) {
          TextInput({ text: this.keyboardText, placeholder: this.keyboardHint, controller: this.keyboardController })
            .id('reaUnityIme').type(this.keyboardSecure ? InputType.Password : InputType.Normal)
            .maxLength(this.keyboardLimit).enterKeyType(EnterKeyType.Done).height(48).width('100%')
            .onChange((value: string) => { this.keyboardText = value; this.keyboardStart = value.length; this.keyboardLength = 0; this.replyKeyboard(0); })
            .onTextSelectionChange((start: number, end: number) => { this.keyboardStart = start; this.keyboardLength = end - start; this.replyKeyboard(0); })
            .onSubmit(() => this.replyKeyboard(1))
          Row({ space: 18 }) {
            Button('取消').backgroundColor('#46505E').onClick(() => this.replyKeyboard(2))
            Button('确定').onClick(() => this.replyKeyboard(1))
          }
        }.padding(16).width('72%').constraintSize({ maxWidth: 720 }).backgroundColor('#F0151B25').borderRadius(12)
      }
      if (this.unityReport.startsWith('兼容性检查未通过') || this.unityReport.startsWith('unity threw:')) {
        Text(this.unityReport).fontColor(Color.White).fontSize(16).padding(20).backgroundColor('#CC000000')
      }
      if (!this.resourcesReady) {
        Column({ space: 18 }) {
          Text('Phigros · Android 资源导入').fontSize(28).fontColor(Color.White)
          if (this.importFailed) { Text('导入未完成').fontColor('#FFB5B5').fontSize(18) }
          Text(this.importStatus).fontSize(16).fontColor(this.importFailed ? '#FFB5B5' : '#DEE5EE').textAlign(TextAlign.Center)
          Text('请先将APK保存到本机。支持相同游戏内容的不同压缩打包方式；导入时会检查版本并显示进度。')
            .fontSize(13).fontColor('#A9B2C0').textAlign(TextAlign.Center)
          if (this.importBusy) {
            LoadingProgress().width(36).height(36).color(Color.White)
          } else {
            Button('选择 Android 原包').onClick(() => { this.chooseOriginalApk(); })
          }
        }.padding(28).width('78%').constraintSize({ maxWidth: 700 }).backgroundColor('#F0151B25').borderRadius(16)
      }
      if (this.authVisible) {
        Column({ space: 14 }) {
          Text(this.sdkTitle).fontSize(22).fontColor(Color.White).fontWeight(FontWeight.Medium)
          Text(this.sdkStatus).fontColor('#E5EAF1').fontSize(16).textAlign(TextAlign.Center)
          if (this.authQr.length > 0) {
            QRCode(this.authQr).width(180).height(180).backgroundColor(Color.White).padding(8)
            Button('打开 TapTap 官方授权页').onClick(() => this.openAuthorization())
          }
          if (!this.authBusy) {
            Button('继续／重试').onClick(() => { if (this.activeAuth === 'login') this.account.begin(); else this.auth.begin(); })
          }
          Button('取消').backgroundColor('#46505E').onClick(() => { if (this.activeAuth === 'login') this.account.cancel(); else this.auth.cancel(); })
          Text('授权在 TapTap 官方页面完成。此测试版仅在内存中保存凭证。')
            .fontColor('#A9B2C0').fontSize(12).textAlign(TextAlign.Center)
        }.padding(24).backgroundColor('#F0151B25').width('60%').constraintSize({ maxWidth: 640 }).borderRadius(12)
      }
      if (this.assistantVisible) {
        GameAssistant({
          gameMode: $gameModeOn,
          backGuard: $backGuardOn,
          lockRefresh: $lockRefresh,
          panelBrightness: $panelBrightness,
          status: $assistantStatus,
          actualRefresh: this.refreshRate,
          actions: this.assistantActions
        })
      }
    }
    .width('100%')
    .height('100%')
    // Game mode: let the engine surface reach into the safe area instead of being inset by it.
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM,
      SafeAreaEdge.START, SafeAreaEdge.END])
  }
}
