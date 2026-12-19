import { DividerMode, HdsTabs, hdsMaterial } from '@kit.UIDesignKit';
import { abilityAccessCtrl, common } from '@kit.AbilityKit';
import { pal } from '../common/Theme';
import {
  DOCK_BAR_HEIGHT,
  DOCK_BOTTOM_MARGIN,
  DOCK_ICON_SIZE,
  DOCK_ITEM_HEIGHT,
  DOCK_ITEM_WIDTH,
  DOCK_LABEL_SIZE,
  DOCK_CONTENT_GAP,
  SPLASH_MIN_MS,
  dockInset
} from '../common/Constants';
import { HomePage } from './HomePage';
import { FavoritesPage } from './FavoritesPage';
import { RecentPage } from './RecentPage';
import { SettingsPage } from './SettingsPage';
import { SelectionDock } from '../components/SelectionDock';
import { FolderDock } from '../components/FolderDock';
import { SplashOverlay } from '../components/SplashOverlay';
import { PrivacyGate } from '../components/PrivacyGate';
import { Prefs } from '../service/Prefs';
import { AppSession } from '../service/AppSession';
import { PRIVACY_VERSION } from '../common/Legal';
import { YLogger } from '../common/YLogger';

// 沉浸光感概用ArkUI体系
import { uiMaterial } from '@kit.ArkUI';

// 应用外壳：一级 HdsTabs + 系统沉浸光感悬浮胶囊。
//
// 实现完全对齐本地 HMTrans（components/BottomDock.ets）：
//   宿主高度 88 / barHeight 52 / barBottomMargin 24 / 菜单项 66×44 / 图标 21 / 文字 10 /
//   gradientMask 透明 + maskHeight 88 / IMMERSIVE + EXQUISITE / thermoCtrl。
// EXQUISITE 是设备光影渲染档位（点光源照亮、折射、边缘光、投影最全）——
// 不要为了「模拟器更好看」降成 GENTLE/ADAPTIVE，那会退化成普通毛玻璃并丢掉点击光效。
// 选中态只做颜色高亮 + 加粗，不铺任何背景色/光晕。
//
// 隐私：privacyReady && privacyAccepted 之前不挂载四个 Tab —— 否则 HomePage.aboutToAppear
// 会立刻扫描 Download 并创建目录，与隐私文案冲突（P0-7）。
@Entry
@Component
struct Index {
  @StorageLink('isDark') isDark: boolean = true;
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  @StorageLink('homeSelecting') homeSelecting: boolean = false;
  // 目录深度是唯一来源：不再额外维护 homeInFolder 全局布尔（P2-15）
  @StorageLink('homeDirDepth') homeDirDepth: number = 0;
  @StorageLink('privacyReady') privacyReady: boolean = false;
  @StorageLink('privacyAccepted') privacyAccepted: boolean = false;
  // service 层（AppSession）没有 UIContext，toast 通过事件桥发到常驻外壳统一弹出
  @StorageLink('appToastTick') @Watch('onAppToast') appToastTick: number = 0;
  @State dockTab: number = 0;
  @State splashDone: boolean = false;
  private splashTimer: number = -1;

  // 启动窗口图标已置为透明，logo 只由应用首帧绘制：
  // 「系统窗口仅背景 → 首帧 logo → 页面」顺序，避免两个 logo 重叠错位。
  aboutToAppear(): void {
    this.splashTimer = setTimeout(() => {
      this.splashDone = true;
    }, SPLASH_MIN_MS);
  }

  aboutToDisappear(): void {
    if (this.splashTimer >= 0) {
      clearTimeout(this.splashTimer);
      this.splashTimer = -1;
    }
  }

  // AppStorage 事件桥：service 层导入完成后弹 toast（UIContext 只在外壳这里可用）
  private onAppToast(): void {
    const msg: string = AppStorage.get<string>('appToastMsg') ?? '';
    if (msg.length > 0) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2600 });
      } catch (err) {
        YLogger.warn('Index: app toast failed ' + (err as Error).message);
      }
    }
  }

  private showSplash(): boolean {
    return !this.splashDone || !this.privacyReady;
  }

  private async onAgreePrivacy(): Promise<void> {
    // 先落盘再放行：同意后立刻强杀也不应再次弹窗（P2-25）；政策版本一并写入（P2-6）
    try {
      await Prefs.setBool('privacyAccepted', true);
      await Prefs.setString('privacyVersion', PRIVACY_VERSION);
    } catch (err) {
      // 落盘失败也要放行本次使用
    }
    this.privacyAccepted = true;
    // 同意前缓存的分享 / 接续在这里补偿处理（P0-7）
    await AppSession.onPrivacyAccepted();
    this.explainPermission();
  }

  private onDeclinePrivacy(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      ctx.terminateSelf().catch((err: Error) => {
        YLogger.warn('Index: terminateSelf failed ' + err.message);
      });
    } catch (err) {
      YLogger.warn('Index: host context failed ' + (err as Error).message);
    }
  }

  // 权限说明：核心播放不需要任何运行时权限，只有「应用接续」需要设备互联权限
  private explainPermission(): void {
    this.getUIContext().showAlertDialog({
      title: '关于权限',
      message: '播放本地视频不需要存储、网络、相机等权限。仅「应用接续」使用设备互联权限，可暂不授权，之后在系统设置中随时开启。',
      autoCancel: true,
      primaryButton: {
        value: '暂不授权',
        action: () => {}
      },
      secondaryButton: {
        value: '允许',
        action: () => {
          this.requestLinkPermission();
        }
      }
    });
  }

  private async requestLinkPermission(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const manager = abilityAccessCtrl.createAtManager();
      await manager.requestPermissionsFromUser(ctx, ['ohos.permission.DISTRIBUTED_DATASYNC']);
    } catch (err) {
      // 用户拒绝或系统不支持：不影响本地播放
    }
  }

  onPageShow(): void {
    // 从播放页返回时刷新列表/收藏/最近
    AppStorage.setOrCreate('refreshTick', (AppStorage.get<number>('refreshTick') ?? 0) + 1);
    // 页面级切换时复位多选（避免从播放页回来后底部仍是「收藏 / 删除」）
    this.homeSelecting = false;
  }

  // 返回键：先退多选 → 再退子目录 → 最后才退出应用（P0-3）
  onBackPress(): boolean {
    if (this.homeSelecting) {
      this.homeSelecting = false;
      return true;
    }
    if (this.homeDirDepth > 0) {
      AppStorage.setOrCreate('homeBackTick', (AppStorage.get<number>('homeBackTick') ?? 0) + 1);
      return true;
    }
    return false;
  }

  // 页面内容底部让位：胶囊上沿 + 12vp
  private contentInset(): number {
    return dockInset(this.safeBottom);
  }

  // 子目录悬浮控件让位：底边距 + 40 控件 + 12 间距
  private folderDockInset(): number {
    return Math.max(DOCK_BOTTOM_MARGIN, this.safeBottom + 8) + 40 + DOCK_CONTENT_GAP;
  }


  private itemColor(on: boolean): ResourceColor {
    return on ? pal(this.isDark).accent : pal(this.isDark).sub;
  }

  private localized(value: ResourceStr): string {
    if (typeof value === 'string') return value;
    try { return this.getUIContext().getHostContext()!.resourceManager.getStringSync(value.id); }
    catch (_) { return ''; }
  }

  // 单个菜单项：图标 + 文字，选中仅变色/加粗（无背景色）
  @Builder
  tabItem(index: number, label: ResourceStr, symbol: Resource) {
    Column({ space: 1 }) {
      SymbolGlyph(symbol)
        .fontSize(DOCK_ICON_SIZE)
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        .fontColor([this.itemColor(this.dockTab === index)])
        .animation({ duration: 180, curve: Curve.EaseOut })
      Text(label)
        .fontSize(DOCK_LABEL_SIZE)
        .fontWeight(this.dockTab === index ? FontWeight.Bold : FontWeight.Regular)
        .fontColor(this.itemColor(this.dockTab === index))
        .animation({ duration: 180, curve: Curve.EaseOut })
    }
    .width(DOCK_ITEM_WIDTH)
    .height(DOCK_ITEM_HEIGHT)
    .justifyContent(FlexAlign.Center)
    .accessibilityText(this.localized(label))

  }

  @Builder
  tabs() {
    // 原 HdsTabs 实现（备份保留；还原时取消本段注释、删除下方原生 Tabs 实现即可）：
    // HdsTabs({ barPosition: BarPosition.End, index: this.dockTab }) {
    //   TabContent() {
    //     Column() {
    //       HomePage({ bottomInset: this.contentInset(), folderInset: this.folderDockInset() })
    //     }
    //     .width('100%')
    //     .height('100%')
    //     .padding({ top: this.safeTop })
    //   }
    //   .backgroundColor(pal(this.isDark).bg)
    //   .tabBar(this.tabItem(0, $r('app.string.ui_home'), $r('sys.symbol.house_fill')))

    //   TabContent() {
    //     Column() {
    //       FavoritesPage({ bottomInset: this.contentInset() })
    //     }
    //     .width('100%')
    //     .height('100%')
    //     .padding({ top: this.safeTop })
    //   }
    //   .backgroundColor(pal(this.isDark).bg)
    //   .tabBar(this.tabItem(1, $r('app.string.ui_favorites'), $r('sys.symbol.star_fill')))

    //   TabContent() {
    //     Column() {
    //       RecentPage({ bottomInset: this.contentInset() })
    //     }
    //     .width('100%')
    //     .height('100%')
    //     .padding({ top: this.safeTop })
    //   }
    //   .backgroundColor(pal(this.isDark).bg)
    //   .tabBar(this.tabItem(2, $r('app.string.ui_recent'), $r('sys.symbol.clock_fill')))

    //   TabContent() {
    //     Column() {
    //       SettingsPage({ bottomInset: this.contentInset() })
    //     }
    //     .width('100%')
    //     .height('100%')
    //     .padding({ top: this.safeTop })
    //   }
    //   .backgroundColor(pal(this.isDark).bg)
    //   .tabBar(this.tabItem(3, $r('app.string.ui_settings_4'), $r('sys.symbol.gearshape_fill')))
    // }
    // .width('100%')
    // .height('100%')
    // .backgroundColor(pal(this.isDark).bg)
    // .barMode(BarMode.Fixed)
    // 多选态：主胶囊收起（高度归零），由 SelectionDock 接管底部
    // 多选态（根目录）由 SelectionDock 接管；进入子目录后主 Dock 整体隐藏（目录内用页面自己的底部浮条）
    // 原设计：子目录隐藏主 Dock（由页面底部三件套接管），多选态也收起
    // .barHeight(this.homeSelecting || this.homeDirDepth > 0 ? 0 : DOCK_BAR_HEIGHT)
    // .barOverlap(true)
    // .barPosition(BarPosition.End)
    // .divider({ mode: DividerMode.NONE })
    // .vertical(false)
    // .scrollable(false)
    // 关闭 Tab 滑动转场：避免标题/空态图标在切页时从右往左闪一下（用户反馈）
    // .animationDuration(0)
    // .cachedMaxCount(4, TabsCacheMode.CACHE_BOTH_SIDE)
    // .barFloatingStyle({
    //   // 4 个入口：菜单项 66vp，宿主宽度按 HMTrans 的 76vp/项换算
    //   barWidth: { smallWidth: 272, mediumWidth: 304, largeWidth: 340 },
    //   barBottomMargin: DOCK_BOTTOM_MARGIN,
    //   // 胶囊外不叠色块/遮罩：透明与折射全部交给系统沉浸材质
    //   // 子目录隐藏 Dock 时把渐变遮罩高度归零，避免残留一层「背景容器」盖住内容
    //   gradientMask: { maskColor: Color.Transparent, maskHeight: this.homeDirDepth > 0 ? 0 : 88 },
    //   adaptToHandedness: false,
    //   systemMaterialEffect: {
    //     materialType: hdsMaterial.MaterialType.IMMERSIVE,
    //     materialLevel: hdsMaterial.MaterialLevel.EXQUISITE
    //   },
    //   thermoCtrl: true
    // })
    // .onSelected((index: number) => {
    //   if (this.dockTab !== index) {
    //     this.dockTab = index;
    //   }
    // })
    // .onChange((index: number) => {
    //   if (this.dockTab !== index) {
    //     this.dockTab = index;
    //   }
    // })

    Tabs({ barPosition: BarPosition.End, index: this.dockTab }) {
      TabContent() {
        Column() {
          HomePage({ bottomInset: this.contentInset(), folderInset: this.folderDockInset() })
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.safeTop })
      }
      .backgroundColor(pal(this.isDark).bg)
      .tabBar(this.tabItem(0, $r('app.string.ui_home'), $r('sys.symbol.house_fill')))

      TabContent() {
        Column() {
          FavoritesPage({ bottomInset: this.contentInset() })
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.safeTop })
      }
      .backgroundColor(pal(this.isDark).bg)
      .tabBar(this.tabItem(1, $r('app.string.ui_favorites'), $r('sys.symbol.star_fill')))

      TabContent() {
        Column() {
          RecentPage({ bottomInset: this.contentInset() })
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.safeTop })
      }
      .backgroundColor(pal(this.isDark).bg)
      .tabBar(this.tabItem(2, $r('app.string.ui_recent'), $r('sys.symbol.clock_fill')))

      TabContent() {
        Column() {
          SettingsPage({ bottomInset: this.contentInset() })
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.safeTop })
      }
      .backgroundColor(pal(this.isDark).bg)
      .tabBar(this.tabItem(3, $r('app.string.ui_settings_4'), $r('sys.symbol.gearshape_fill')))
    }
    .width('100%')
    .height('100%')
    .backgroundColor(pal(this.isDark).bg)
    .barMode(BarMode.Fixed)
    // 多选态：主胶囊收起（高度归零），由 SelectionDock 接管底部
    .barHeight(this.homeSelecting || this.homeDirDepth > 0 ? 0 : DOCK_BAR_HEIGHT)
    .barOverlap(true)
    .barPosition(BarPosition.End)
    .vertical(false)
    .scrollable(false)
    .animationDuration(0)
    .cachedMaxCount(4, TabsCacheMode.CACHE_BOTH_SIDE)
    .barFloatingStyle({
      // 4 个入口：菜单项 66vp，宿主宽度按 HMTrans 的 76vp/项换算
      barWidth: { smallBarWidth: 272, mediumBarWidth: 304, largeBarWidth: 340 },
      barBottomMargin: DOCK_BOTTOM_MARGIN,
      // 胶囊外不叠色块/遮罩：透明与折射全部交给系统沉浸材质；
      // 子目录隐藏 Dock 时把遮罩高度归零，避免残留一层「背景容器」盖住内容
      maskColor: Color.Transparent,
      maskHeight: this.homeDirDepth > 0 ? 0 : 88,
      adaptToHandedness: false,
      systemMaterial: new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.THIN, // 底部页签推荐薄样式
        applyShadow: true,
        interactive: true,
        lightEffect: { color: Color.White }
      })
    })
    .onSelected((index: number) => {
      if (this.dockTab !== index) {
        this.dockTab = index;
      }
    })
    .onChange((index: number) => {
      if (this.dockTab !== index) {
        this.dockTab = index;
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.showSplash()) {
        // 首帧只有 logo；系统启动窗口无图标，不会形成双 logo
        SplashOverlay()
      } else if (this.privacyReady) {
        // 隐私同意前不挂载任何业务页面（P0-7）
        if (this.privacyAccepted) {
          this.tabs()

          // 多选态底部胶囊：收藏 / 删除（子目录由 FolderDock 接管）
          if (this.homeSelecting && this.homeDirDepth === 0) {
            SelectionDock({
              onAction: (action: string) => {
                AppStorage.setOrCreate('homeAction', action);
                AppStorage.setOrCreate('homeActionTick',
                  (AppStorage.get<number>('homeActionTick') ?? 0) + 1);
              }
            })
          }

          // 子目录底部三件套：与首页主 Dock 完全同层、同材质的悬浮单胶囊。
          // 宿主透明，内容一直可见到屏幕底部；列表 bottomInset=88 保证最后一项能滚到胶囊上方。
          if (this.homeDirDepth > 0 && !this.homeSelecting) {
            FolderDock()
          }

        } else {
          // 首次启动隐私同意（参考 HMTrans）：不同意则退出
          PrivacyGate({
            onAgree: () => this.onAgreePrivacy(),
            onDecline: () => this.onDeclinePrivacy()
          })
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(pal(this.isDark).bg)
  }
}
