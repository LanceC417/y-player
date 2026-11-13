import { pal } from '../common/Theme';
import { PRIVACY_PARAGRAPHS, PRIVACY_TITLE, PRIVACY_VERSION } from '../common/Legal';

// 隐私政策全文面板：隐私弹窗与设置页「隐私与本地数据」共用同一份文案。
@Component
export struct PrivacyPolicyPanel {
  @StorageLink('isDark') isDark: boolean = true;
  onClose: () => void = () => {};

  private isHeading(line: string): boolean {
    return line.startsWith('一、') || line.startsWith('二、') || line.startsWith('三、') ||
      line.startsWith('四、') || line.startsWith('五、');
  }

  build() {
    Column() {
      Row() {
        Text(PRIVACY_TITLE)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(pal(this.isDark).text)
        Blank()
        Text('v' + PRIVACY_VERSION)
          .fontSize(11)
          .fontColor(pal(this.isDark).sub)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 18, bottom: 10 })

      Scroll() {
        Column({ space: 10 }) {
          ForEach(PRIVACY_PARAGRAPHS, (line: string, idx: number) => {
            Text(line)
              .fontSize(this.isHeading(line) ? 15 : 13)
              .lineHeight(22)
              .fontWeight(this.isHeading(line) ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.isHeading(line) ? pal(this.isDark).text : pal(this.isDark).sub)
              .width('100%')
              .textAlign(TextAlign.Start)
          }, (line: string, idx: number) => idx.toString() + line)
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 4, bottom: 12 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.TopStart)

      Text('关闭')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(pal(this.isDark).accent)
        .width('100%')
        .height(48)
        .textAlign(TextAlign.Center)
        .onClick(() => this.onClose())
    }
    .width('88%')
    .height('76%')
    .borderRadius(24)
    .backgroundColor(pal(this.isDark).surface)
    .clip(true)
    .shadow({ radius: 30, color: '#40000000', offsetY: 10 })
  }
}
