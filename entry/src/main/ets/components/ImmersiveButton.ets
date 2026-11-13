// 播控层圆形按钮（画面之上恒为深色底 + 白字）。
// 普通内容区 systemMaterial 不生效（docs/07-踩坑记录 §12），这里使用明确的半透明底板 + 细描边。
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
      .onClick(() => this.onTap())
  }
}
