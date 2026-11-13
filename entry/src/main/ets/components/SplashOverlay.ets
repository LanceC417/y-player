import { pal } from '../common/Theme';
import { APP_NAME } from '../common/Constants';

// 开屏层：只负责「第一帧就是 logo」。
// 注意：不要做淡入动画 —— 系统启动窗口消失后如果先出现一帧背景再淡入 logo，
// 用户会感知成「先进页面、再弹 logo」。这里静态全量显示，由 Index 控制何时挂载页面。
@Component
export struct SplashOverlay {
  @StorageLink('isDark') isDark: boolean = true;

  build() {
    Column({ space: 16 }) {
      Image($r('app.media.app_icon'))
        .width(108)
        .height(108)
        .borderRadius(26)
        .objectFit(ImageFit.Contain)
        .shadow({ radius: 24, color: '#33000000', offsetY: 8 })
      Text(APP_NAME)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(pal(this.isDark).text)
      Text('本地 · 离线 · 不改原片')
        .fontSize(12)
        .fontColor(pal(this.isDark).sub)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(pal(this.isDark).bg)
  }
}
