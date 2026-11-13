import { GLASS_THIN } from '../common/Glass';

// 播控层圆形按钮（画面之上恒为深色底 + 白字），材质由系统绘制（API 26 沉浸光感）。
@Component
export struct ImmersiveButton {
  glyph: string = '‹';
  btnSize: number = 40;
  onTap: () => void = () => {};

  build() {
    Text(this.glyph)
      .fontSize(this.btnSize * 0.5)
      .fontColor('#FFFFFF')
      .textAlign(TextAlign.Center)
      .width(this.btnSize)
      .height(this.btnSize)
      .borderRadius(this.btnSize / 2)
      .backgroundColor('#33000000')
      .border({ width: 0.5, color: '#26FFFFFF' })
      .systemMaterial(GLASS_THIN)
      .onClick(() => this.onTap())
  }
}
