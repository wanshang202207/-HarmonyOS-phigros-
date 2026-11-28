/**
 * In-game assistant panel for this fork (system-style grid).
 *
 * Opens **only** from a small handle in the top-right corner: no edge swipe and no two-finger hold,
 * so the system's own gestures (screen recognition, knuckle screenshot / screen record) and the
 * upstream sheet's double-back shortcut keep working untouched.
 *
 * The refresh tile drives the real frame-rate request upstream added for the XComponent
 * (OH_NativeXComponent_SetExpectedFrameRateRange), so it changes what the panel actually runs at,
 * not just what the engine is told.
 */
export interface AssistantActions {
  close: () => void;
  reapplyWindow: () => void;
  screenshot: () => void;
  quit: () => void;
  cycleFrameRate: () => void;
  cycleBrightness: () => void;
}

export const EMPTY_ASSISTANT_ACTIONS: AssistantActions = {
  close: (): void => { },
  reapplyWindow: (): void => { },
  screenshot: (): void => { },
  quit: (): void => { },
  cycleFrameRate: (): void => { },
  cycleBrightness: (): void => { }
};

const TILE_BG: string = '#2A3546';
const TILE_ON: string = '#78C8FF';
const LABEL: string = '#9FB0C6';
const VALUE: string = '#6FE3C4';

@Component
export struct GameAssistant {
  @Link gameMode: boolean;
  @Link frameHz: number;
  @Link panelBrightness: number;
  @Link status: string;
  @Prop actualRefresh: number;
  actions: AssistantActions = EMPTY_ASSISTANT_ACTIONS;

  private confirmQuit(): void {
    AlertDialog.show({
      title: '退出游戏',
      message: '将关闭当前游戏进程，未结算的进度可能丢失。确定退出吗？',
      primaryButton: { value: '取消', action: (): void => { } },
      secondaryButton: {
        value: '退出',
        fontColor: '#E84026',
        action: (): void => { this.actions.quit(); }
      }
    });
  }

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .onClick(() => this.actions.close())

      Column({ space: 14 }) {
        Row({ space: 10 }) {
          Text('游戏助手').fontSize(21).fontColor(Color.White).fontWeight(FontWeight.Medium)
          Text('Phigros · 4.1.0.1').fontSize(11).fontColor('#7D8A9C')
          Blank()
          Text(this.actualRefresh > 0 ? this.actualRefresh.toFixed(0) + ' Hz' : '— Hz')
            .fontSize(12).fontColor(VALUE)
          Button('关闭').fontSize(12).height(30).fontColor(Color.White)
            .backgroundColor('#33FFFFFF').onClick(() => this.actions.close())
        }.width('100%')

        Divider().color('#1FFFFFFF')

        Row({ space: 34 }) {
          Column({ space: 6 }) {
            Text('⟳').fontSize(19).fontColor(this.frameHz > 0 ? '#0B1220' : '#E8EFF9')
              .textAlign(TextAlign.Center).width(46).height(46).borderRadius(23)
              .backgroundColor(this.frameHz > 0 ? TILE_ON : TILE_BG)
            Text('帧率').fontSize(12).fontColor(LABEL)
            Text(this.frameHz > 0 ? '请求 ' + this.frameHz + ' Hz' : '跟随系统')
              .fontSize(10).fontColor(VALUE)
          }.onClick(() => this.actions.cycleFrameRate())

          Column({ space: 6 }) {
            Text('◉').fontSize(19).fontColor('#E8EFF9')
              .textAlign(TextAlign.Center).width(46).height(46).borderRadius(23)
              .backgroundColor(TILE_BG)
            Text('截屏').fontSize(12).fontColor(LABEL)
            Text('存应用目录').fontSize(10).fontColor(VALUE)
          }.onClick(() => this.actions.screenshot())

          Column({ space: 6 }) {
            Text('☀').fontSize(19).fontColor('#E8EFF9')
              .textAlign(TextAlign.Center).width(46).height(46).borderRadius(23)
              .backgroundColor(TILE_BG)
            Text('亮度锁定').fontSize(12).fontColor(LABEL)
            Text(Math.round(this.panelBrightness * 100) + '%').fontSize(10).fontColor(VALUE)
          }.onClick(() => this.actions.cycleBrightness())

          Blank()
        }.width('100%')

        Row({ space: 34 }) {
          Column({ space: 6 }) {
            Text('⛶').fontSize(19).fontColor('#E8EFF9')
              .textAlign(TextAlign.Center).width(46).height(46).borderRadius(23)
              .backgroundColor(TILE_BG)
            Text('沉浸式').fontSize(12).fontColor(LABEL)
            Text('重新应用').fontSize(10).fontColor(VALUE)
          }.onClick(() => this.actions.reapplyWindow())

          Column({ space: 6 }) {
            Text('⚡').fontSize(19).fontColor(this.gameMode ? '#0B1220' : '#E8EFF9')
              .textAlign(TextAlign.Center).width(46).height(46).borderRadius(23)
              .backgroundColor(this.gameMode ? TILE_ON : TILE_BG)
            Text('高性能').fontSize(12).fontColor(LABEL)
            Text(this.gameMode ? '常亮已开' : '已关').fontSize(10).fontColor(VALUE)
          }.onClick(() => { this.gameMode = !this.gameMode; })

          Column({ space: 6 }) {
            Text('⏻').fontSize(19).fontColor('#FFB3A7')
              .textAlign(TextAlign.Center).width(46).height(46).borderRadius(23)
              .backgroundColor('#3A2226')
            Text('退出游戏').fontSize(12).fontColor(LABEL)
            Text('需二次确认').fontSize(10).fontColor(VALUE)
          }.onClick(() => this.confirmQuit())

          Blank()
        }.width('100%')

        if (this.status.length > 0) {
          Text(this.status).fontSize(11).fontColor(LABEL).width('100%')
        }
      }
      .padding(20)
      .width('70%')
      .constraintSize({ maxWidth: 900 })
      .backgroundColor('#F2151B25')
      .borderRadius(18)
    }
    .width('100%')
    .height('100%')
  }
}
