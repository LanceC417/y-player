import { pal } from '../common/Theme';

// 开屏层：只负责「第一帧就是 logo」。
// 注意：不要做淡入动画 —— 系统启动窗口消失后如果先出现一帧背景再淡入 logo，
// 用户会感知成「先进页面、再弹 logo」。这里静态全量显示，由 Index 控制何时挂载页面。
@Component
export struct SplashOverlay {
  @StorageLink('isDark') isDark: boolean = true;

  build() {
    Column() {
      Image($r('app.media.startup_logo'))
        .width(this.getUIContext().px2vp(256))
        .height(this.getUIContext().px2vp(256))
        .objectFit(ImageFit.Contain)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(pal(this.isDark).bg)
  }
}
