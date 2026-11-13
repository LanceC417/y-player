import { pal } from '../common/Theme';
import { APP_NAME } from '../common/Constants';
import { PRIVACY_SUMMARY, PRIVACY_TITLE } from '../common/Legal';
import { PrivacyPolicyPanel } from './PrivacyPolicyPanel';

// 首次启动的隐私同意浮层（参考 HMTrans 的隐私弹窗）：
// 不同意则退出应用；同意后落盘，之后再启动不再出现。
@Component
export struct PrivacyGate {
  @StorageLink('isDark') isDark: boolean = true;
  onAgree: () => void = () => {};
  onDecline: () => void = () => {};
  @State showPolicy: boolean = false;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.isDark ? '#B3000000' : '#66000000')

      if (this.showPolicy) {
        PrivacyPolicyPanel({ onClose: () => { this.showPolicy = false; } })
      } else {
        Column({ space: 14 }) {
          Text('欢迎使用 ' + APP_NAME)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(pal(this.isDark).text)
          Text(PRIVACY_SUMMARY)
            .fontSize(13)
            .lineHeight(21)
            .fontColor(pal(this.isDark).sub)
            .textAlign(TextAlign.Center)
          Text('继续使用即表示你已阅读并同意《' + PRIVACY_TITLE + '》')
            .fontSize(12)
            .fontColor(pal(this.isDark).sub)
            .textAlign(TextAlign.Center)
            .margin({ top: 2 })
          Text('查看隐私政策')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(pal(this.isDark).accent)
            .padding({ top: 6, bottom: 6 })
            .onClick(() => { this.showPolicy = true; })
          Row({ space: 10 }) {
            Button('不同意并退出')
              .type(ButtonType.Normal)
              .layoutWeight(1)
              .height(44)
              .borderRadius(12)
              .fontSize(14)
              .fontColor(pal(this.isDark).sub)
              .backgroundColor(this.isDark ? '#1FFFFFFF' : '#0F000000')
              .onClick(() => this.onDecline())
            Button('同意并继续')
              .type(ButtonType.Normal)
              .layoutWeight(1)
              .height(44)
              .borderRadius(12)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(pal(this.isDark).onAccent)
              .backgroundColor(pal(this.isDark).accent)
              .onClick(() => this.onAgree())
          }
          .width('100%')
          .margin({ top: 6 })
        }
        .width('86%')
        .padding({ left: 22, right: 22, top: 24, bottom: 20 })
        .borderRadius(24)
        .backgroundColor(pal(this.isDark).surface)
        .shadow({ radius: 30, color: '#40000000', offsetY: 10 })
      }
    }
    .width('100%')
    .height('100%')
  }
}
