import { pal } from '../common/Theme';
import { APP_NAME } from '../common/Constants';

// 开屏动画层：应用图标 + 名称，淡入后在启动完成时淡出（由 Index 控制显示时长）。
@Component
export struct SplashOverlay {
  @StorageLink('isDark') isDark: boolean = true;
  @State shown: boolean = false;

  aboutToAppear(): void {
    // 轻微的放大 + 淡入，避免生硬的静态图标
    animateTo({ duration: 520, curve: Curve.EaseOut }, () => {
      this.shown = true;
    });
  }

  build() {
    Column({ space: 16 }) {
      Image($r('app.media.app_icon'))
        .width(108)
        .height(108)
        .borderRadius(26)
        .objectFit(ImageFit.Contain)
        .shadow({ radius: 24, color: '#33000000', offsetY: 8 })
        .scale({ x: this.shown ? 1 : 0.88, y: this.shown ? 1 : 0.88 })
        .opacity(this.shown ? 1 : 0)
      Text(APP_NAME)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(pal(this.isDark).text)
        .opacity(this.shown ? 1 : 0)
      Text('本地 · 离线 · 不改原片')
        .fontSize(12)
        .fontColor(pal(this.isDark).sub)
        .opacity(this.shown ? 1 : 0)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(pal(this.isDark).bg)
  }
}
