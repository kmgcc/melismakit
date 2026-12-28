(() => {
  const REPO = "https://github.com/kmgcc/melismakit/blob/main";

  const COPY = {
    zh: {
      pageTitle: "MelismaKit — 面向 Apple 平台的原生 Swift 音乐界面组件库",
      pageDescription: "面向 macOS 15+、iOS 18+ 与 iPadOS 18+ 的原生 Swift 音乐界面组件库，提供逐字歌词渲染、封面流动渐变背景、弹簧动效播放控件与 8 种歌词格式处理。",
      "nav.aria": "主导航",
      "nav.showcase": "演示",
      "nav.modules": "模块",
      "nav.install": "安装",
      "nav.docs": "文档",
      "lang.aria": "切换语言",

      "hero.subtitle": "面向 macOS 15+、iOS 18+ 与 iPadOS 18+ 的原生 Swift 音乐界面组件库",
      "hero.lead": "提供逐字歌词渲染、封面流动渐变背景、弹簧动效播放控件，以及 8 种歌词格式的解析与转换。",
      "hero.specsAria": "核心规格",
      "hero.spec1": "Swift 6.1+",
      "hero.spec2": "Metal & Core Animation",
      "hero.spec3": "6 个独立模块",
      "hero.spec4": "零第三方依赖",
      "hero.spec5": "AGPL-3.0",
      "hero.ctaGithub": "查看 GitHub",
      "hero.ctaInstall": "快速开始",
      "hero.earlyNote": "MelismaKit 仍处于早期发展阶段，仍在持续打磨中，欢迎反馈问题、分享使用体验或参与贡献。",

      "showcase.title": "渲染与动效预览",
      "showcase.desc": "由 Core Text 排版并通过单条 Metal 管线统一绘制，渲染节奏跟随显示刷新率，在支持的设备上最高为 120 Hz ProMotion。",
      "showcase.playbackAlt": "MelismaKit 两首曲目的并排动态播放预览，展示逐字扫亮、对唱分列、中文翻译、流动背景与景深模糊",
      "showcase.playbackTitle": "逐字歌词与流动背景并排播放",
      "showcase.playbackText": "字形缓存至单通道纹理图集，逐字扫亮与上下边缘羽化在着色器中解析完成，长音重音辉光与非焦点行景深模糊独立计算。",
      "showcase.wordAlt": "活跃行逐字扫亮与对唱分列",
      "showcase.wordTitle": "逐字扫亮与对唱分列",
      "showcase.wordText": "支持平滑逐字扫亮、离散高亮、对唱左右分列与多语种翻译副行。",
      "showcase.rubyAlt": "主文本上方的日文 Ruby 注音与罗马音",
      "showcase.rubyTitle": "日文 Ruby 注音与罗马音",
      "showcase.rubyText": "支持主文本上方 Ruby 振假名、逐字对齐罗马音、RTL 文本与独立拉丁和 CJK 字体字重。",
      "showcase.interludeAlt": "演唱间隙的间奏三点呼吸指示",
      "showcase.interludeTitle": "间奏三点呼吸指示",
      "showcase.interludeText": "演唱间隙展示三点呼吸节拍，随乐句衔接自动展开与收起。",
      "showcase.glowAlt": "长音节重音上浮、辉光与伴唱",
      "showcase.glowTitle": "长音重音辉光与伴唱",
      "showcase.glowText": "长音节触发上浮缩放与独立辉光，伴唱行按时间轴独立展开与收缩。",
      "showcase.backdropAlt": "MelismaBackground 三种不同配色封面的实时 Metal 流动背景效果",
      "showcase.backdropTitle": "流动封面背景",
      "showcase.backdropText": "从专辑封面提取主色调，经 Metal 流体网格与降采样高斯模糊生成渐变光影。支持感知色域调节与四频段音频能量律动，暂停且过渡结束后停止渲染循环。",
      "showcase.controlsAlt": "MelismaControls 播放、暂停形变与上一曲、下一曲三箭头接力动画演示",
      "showcase.controlsTitle": "物理弹簧播放控件",
      "showcase.controlsText": "提供播放/暂停形变按钮、三箭头接力切歌按钮与三键控制条，动效由 Core Animation 渲染服务器执行，适配双端交互尺寸、触觉反馈与减少动态效果。",

      "modules.title": "六个公开模块",
      "modules.desc": "每个模块可单独链接，不引入第三方依赖，不发起网络请求，全部附带 PrivacyInfo.xcprivacy。",
      "modules.kitDesc": "歌词计时、Core Text 排版、Metal 渲染，以及 SwiftUI、AppKit 与 UIKit 视图入口。",
      "modules.modelDesc": "格式无关的歌词值模型、时间片段与元数据语义，不依赖图形或界面框架。",
      "modules.formatsTag": "8 种格式",
      "modules.formatsDesc": "TTML、LRC、LRC-A2、YRC、QRC、LYS、LYL、LQE 的自动识别、解析、修复、清洗、合并与转换。",
      "modules.bgDesc": "封面驱动的流动渐变背景视图与可复用 BackdropRenderPass，支持调色分级与四频段音频能量律动。",
      "modules.controlsDesc": "播放/暂停矢量形变按钮、三箭头接力切歌按钮与 TransportControls 三键控制条。",
      "modules.stageDesc": "将流动背景与逐字歌词合入同一块 Metal 画布与单条命令流，支持可配置背景帧步长（默认每两帧重绘一次）。",
      "modules.readGuide": "阅读指南 →",
      "modules.kitHref": `${REPO}/Documentation/LYRICS.md`,
      "modules.modelHref": `${REPO}/Documentation/MODEL.md`,
      "modules.formatsHref": `${REPO}/Documentation/FORMATS.md`,
      "modules.bgHref": `${REPO}/Documentation/BACKGROUND.md`,
      "modules.controlsHref": `${REPO}/Documentation/CONTROLS.md`,
      "modules.stageHref": `${REPO}/Documentation/STAGE.md`,

      "install.title": "安装与运行边界",
      "install.desc": "通过 Swift Package Manager 接入，支持 macOS 15+、iOS 18+ 与 iPadOS 18+，需 Swift 6.1+（Xcode 16.3+）。",
      "install.copy": "复制",
      "install.copied": "已复制",
      "install.copyFailed": "复制失败",
      "install.productHint": "在目标中按需链接 MelismaKit、MelismaStage、MelismaFormats 等公开产物。",
      "install.gettingStarted": "快速开始与接入示例 →",
      "install.gettingStartedHref": `${REPO}/Documentation/GETTING_STARTED.md`,
      "install.playground": "打开 MelismaPlayground 交互示例 →",
      "install.playgroundHref": `${REPO}/Examples/MelismaPlayground/README.md`,
      "install.limitsTitle": "已知限制与硬件条件",
      "install.limit1Term": "Metal 渲染依赖",
      "install.limit1Desc": "歌词与流动背景无 CPU 绘制回退，在无 Metal 设备的虚拟机中视图保持空白。纯格式解析可单独链接 MelismaFormats 或 MelismaModel。",
      "install.limit2Term": "画布内 Plus Lighter 混色",
      "install.limit2Desc": "MelismaStage 中读取背景像素的混色与自适应辉光需要 Apple GPU family 7（A14 / M1 及更新机型），模拟器和更早机型仅显示近似效果。",
      "install.limit3Term": "API 兼容与维护节奏",
      "install.limit3Desc": "1.x 遵循 SemVer 并以 Swift 源码兼容为目标。实际刷新率取决于设备与负载，当前为单人业余维护。",

      "projects.title": "使用案例与相关项目",
      "projects.desc": "如果你的应用接入了 MelismaKit，欢迎通过 Pull Request 或 Issue 补充项目信息与实际使用反馈。",
      "projects.adopterTag": "使用案例",
      "projects.relatedTag": "相关项目",
      "projects.muciDesc": "面向 macOS 的原生本地音乐播放器，使用 MelismaKit 驱动逐字歌词、流动封面背景与播放控件。",
      "projects.meloxDesc": "面向 iOS 与 macOS 的原生第三方网易云音乐客户端，使用 MelismaKit 渲染双端逐字歌词。",
      "projects.wavesDesc": "参考 Apple 系统动效实现的音频频谱可视化组件，支持 Swift 与 Web，可与 MelismaKit 搭配使用。",
      "projects.website": "网站 →",

      "footer.linksAria": "文档与仓库链接",
      "footer.docs": "文档总览",
      "footer.docsHref": `${REPO}/Documentation/README.md`,
      "footer.changelog": "变更记录",
      "footer.changelogHref": `${REPO}/CHANGELOG.md`,
      "footer.roadmap": "公开路线图",
      "footer.roadmapHref": `${REPO}/Documentation/ROADMAP.md`,
      "footer.stability": "API 稳定性",
      "footer.stabilityHref": `${REPO}/Documentation/API_STABILITY.md`,
      "footer.security": "安全策略",
      "footer.securityHref": `${REPO}/SECURITY.md#%E5%AE%89%E5%85%A8%E7%AD%96%E7%95%A5`,
      "footer.contributing": "贡献指南",
      "footer.contributingHref": `${REPO}/CONTRIBUTING.md#%E8%B4%A1%E7%8C%AE%E6%8C%87%E5%8D%97`,
      "footer.amllPrefix": "歌词排版、动效曲线与部分格式规则参考",
      "footer.amllMid": "（",
      "footer.amllSuffix": " 与社区贡献者），并在 Apple 平台上以原生 Swift、Metal、Core Text 与 Core Animation 重新实现。",
      "footer.licensePrefix": "以",
      "footer.licenseSuffix": "许可分发",
      "footer.notice": "版权归属与第三方声明（NOTICE）"
    },

    en: {
      pageTitle: "MelismaKit — Native Music UI Toolkit for Apple Platforms",
      pageDescription: "Native Swift music UI toolkit for macOS 15+, iOS 18+, and iPadOS 18+: word-timed lyrics rendering, artwork-driven fluid gradient backdrops, spring transport controls, and 8-format lyric parsing.",
      "nav.aria": "Primary navigation",
      "nav.showcase": "Preview",
      "nav.modules": "Modules",
      "nav.install": "Install",
      "nav.docs": "Docs",
      "lang.aria": "Switch language",

      "hero.subtitle": "Native Music UI Toolkit for Apple Platforms",
      "hero.lead": "Word-timed lyrics rendering, artwork-driven fluid gradient backdrops, spring-animated transport controls, and 8-format lyric parsing for macOS 15+, iOS 18+, and iPadOS 18+.",
      "hero.specsAria": "Key specifications",
      "hero.spec1": "Swift 6.1+",
      "hero.spec2": "Metal & Core Animation",
      "hero.spec3": "6 Public Modules",
      "hero.spec4": "Zero Dependencies",
      "hero.spec5": "AGPL-3.0",
      "hero.ctaGithub": "View on GitHub",
      "hero.ctaInstall": "Quick Start",
      "hero.earlyNote": "MelismaKit is still in its early stages and under active refinement. Bug reports, real-world feedback, and contributions are welcome.",

      "showcase.title": "Rendering & Motion Preview",
      "showcase.desc": "Laid out with Core Text and drawn through a single Metal pipeline at the display refresh rate, up to 120 Hz on supported ProMotion devices.",
      "showcase.playbackAlt": "Side-by-side animated playback preview of MelismaKit showing word-level sweep, duet alignment, translations, fluid backdrop, and depth-of-field blur",
      "showcase.playbackTitle": "Live Word-Timed Lyrics & Fluid Backdrop",
      "showcase.playbackText": "Glyphs are cached in a single-channel texture atlas, word sweep and edge fades are evaluated analytically in the shader, and emphasis glow and out-of-focus depth-of-field blur are computed per row.",
      "showcase.wordAlt": "Word sweep highlight and duet alignment",
      "showcase.wordTitle": "Word Sweep & Duet Alignment",
      "showcase.wordText": "Supports continuous word-by-word sweep, discrete highlighting, duet split alignment, and multi-language translations.",
      "showcase.rubyAlt": "Japanese Ruby annotations and romanization above primary text",
      "showcase.rubyTitle": "Japanese Ruby & Romanization",
      "showcase.rubyText": "Renders Ruby furigana above primary text, word-aligned romanization, RTL scripts, and independent Latin/CJK fonts and weights.",
      "showcase.interludeAlt": "Three-dot interlude breathing indicator",
      "showcase.interludeTitle": "Interlude Three-Dot Indicator",
      "showcase.interludeText": "Displays a three-dot breathing indicator during instrumental breaks, expanding and retracting around vocal phrases.",
      "showcase.glowAlt": "Long-syllable emphasis float, glow, and background vocals",
      "showcase.glowTitle": "Emphasis Float, Glow & Background Vocals",
      "showcase.glowText": "Long syllables lift and glow while background vocal lines expand and collapse on their own timing.",
      "showcase.backdropAlt": "Three live Metal MelismaBackground fluid renders generated from distinct artwork palettes",
      "showcase.backdropTitle": "Fluid Artwork Backdrop",
      "showcase.backdropText": "Extracts palettes from album artwork into a Metal fluid mesh and downsampled Gaussian blur. Supports perceptual tone controls and 4-band audio energy reactivity, stopping its render loop once paused transitions settle.",
      "showcase.controlsAlt": "Animated demonstration of MelismaControls play/pause morphing and three-arrow skip relay",
      "showcase.controlsTitle": "Spring-Animated Transport Controls",
      "showcase.controlsText": "Morphing play/pause button, three-arrow vector relay skip buttons, and a three-button transport bar driven on the Core Animation render server, with platform sizing, haptics, and Reduce Motion support.",

      "modules.title": "Six Public Modules",
      "modules.desc": "Link only the products your target needs. Zero third-party dependencies, no network requests, and every public module bundles PrivacyInfo.xcprivacy.",
      "modules.kitDesc": "Lyric timing, Core Text layout, Metal rendering, and SwiftUI, AppKit, and UIKit view entry points.",
      "modules.modelDesc": "Format-agnostic lyric value model, timing semantics, and metadata with no UI or graphics dependencies.",
      "modules.formatsTag": "8 Formats",
      "modules.formatsDesc": "Auto-detection, parsing, repair, credit cleaning, side-track merging, and conversion across TTML, LRC, LRC-A2, YRC, QRC, LYS, LYL, and LQE.",
      "modules.bgDesc": "Artwork-driven fluid backdrop views and reusable BackdropRenderPass with tone grading and 4-band audio energy reactivity.",
      "modules.controlsDesc": "Morphing play/pause button, three-arrow skip controls, and the TransportControls three-button bar.",
      "modules.stageDesc": "Composites the fluid backdrop and word-timed lyrics into one Metal layer and command stream with configurable backdrop frame stride (default: every second frame).",
      "modules.readGuide": "Read guide →",
      "modules.kitHref": `${REPO}/Documentation/en/LYRICS.md`,
      "modules.modelHref": `${REPO}/Documentation/en/MODEL.md`,
      "modules.formatsHref": `${REPO}/Documentation/en/FORMATS.md`,
      "modules.bgHref": `${REPO}/Documentation/en/BACKGROUND.md`,
      "modules.controlsHref": `${REPO}/Documentation/en/CONTROLS.md`,
      "modules.stageHref": `${REPO}/Documentation/en/STAGE.md`,

      "install.title": "Installation & Boundaries",
      "install.desc": "Add via Swift Package Manager for macOS 15+, iOS 18+, and iPadOS 18+ with Swift 6.1+ (Xcode 16.3+).",
      "install.copy": "Copy",
      "install.copied": "Copied",
      "install.copyFailed": "Copy failed",
      "install.productHint": "Link MelismaKit, MelismaStage, MelismaFormats, or any other public product in your target as needed.",
      "install.gettingStarted": "Getting Started & Integration Examples →",
      "install.gettingStartedHref": `${REPO}/Documentation/en/GETTING_STARTED.md`,
      "install.playground": "Explore MelismaPlayground Interactive App →",
      "install.playgroundHref": `${REPO}/Examples/MelismaPlayground/README.en.md`,
      "install.limitsTitle": "Known Limitations & Hardware Notes",
      "install.limit1Term": "Metal requirement",
      "install.limit1Desc": "Lyrics and backdrop views have no CPU fallback and remain blank on non-Metal VMs. For pure parsing, link MelismaFormats or MelismaModel alone.",
      "install.limit2Term": "In-canvas Plus Lighter blending",
      "install.limit2Desc": "Reading live backdrop pixels inside MelismaStage for Plus Lighter blending and adaptive glow requires Apple GPU family 7 (A14 / M1 or newer); simulators and older GPUs fall back to an approximation.",
      "install.limit3Term": "API compatibility & cadence",
      "install.limit3Desc": "1.x targets Swift source compatibility under SemVer. Actual refresh rates depend on device and workload; maintained independently in spare time.",

      "projects.title": "Adopters & Related Projects",
      "projects.desc": "If your app ships with MelismaKit, feel free to open a pull request or issue with your project details and integration notes.",
      "projects.adopterTag": "Adopter",
      "projects.relatedTag": "Related",
      "projects.muciDesc": "Native local music player for macOS powered by MelismaKit for word-timed lyrics, fluid cover backdrops, and transport controls.",
      "projects.meloxDesc": "Native third-party NetEase Cloud Music client for iOS and macOS rendering word-timed lyrics with MelismaKit.",
      "projects.wavesDesc": "Audio spectrum visualizer inspired by Apple system animations for Swift and the web, designed to pair alongside MelismaKit.",
      "projects.website": "Website →",

      "footer.linksAria": "Documentation and repository links",
      "footer.docs": "Documentation",
      "footer.docsHref": `${REPO}/Documentation/en/README.md`,
      "footer.changelog": "Changelog",
      "footer.changelogHref": `${REPO}/Documentation/en/CHANGELOG.md`,
      "footer.roadmap": "Roadmap",
      "footer.roadmapHref": `${REPO}/Documentation/en/ROADMAP.md`,
      "footer.stability": "API Stability",
      "footer.stabilityHref": `${REPO}/Documentation/en/API_STABILITY.md`,
      "footer.security": "Security Policy",
      "footer.securityHref": `${REPO}/SECURITY.md#security-policy`,
      "footer.contributing": "Contributing",
      "footer.contributingHref": `${REPO}/CONTRIBUTING.md#contributing`,
      "footer.amllPrefix": "Lyric layout, motion curves, and format rules draw inspiration from ",
      "footer.amllMid": " (",
      "footer.amllSuffix": " and contributors), reimplemented natively for Apple platforms using Swift, Metal, Core Text, and Core Animation.",
      "footer.licensePrefix": "Distributed under ",
      "footer.licenseSuffix": "",
      "footer.notice": "Copyright & Third-Party Notices (NOTICE)"
    }
  };

  let currentLang = "zh";
  let copyResetTimer = null;

  function setLanguage(lang, persist) {
    if (!COPY[lang]) return;
    currentLang = lang;
    const dict = COPY[lang];

    document.documentElement.lang = lang === "zh" ? "zh-CN" : "en";
    document.title = dict.pageTitle;

    const descMeta = document.querySelector('meta[name="description"]');
    if (descMeta) {
      descMeta.setAttribute("content", dict.pageDescription);
    }

    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const key = el.getAttribute("data-i18n");
      if (key in dict) {
        el.textContent = dict[key];
      }
    });

    document.querySelectorAll("[data-i18n-alt]").forEach((el) => {
      const key = el.getAttribute("data-i18n-alt");
      if (key in dict) {
        el.setAttribute("alt", dict[key]);
      }
    });

    document.querySelectorAll("[data-i18n-href]").forEach((el) => {
      const key = el.getAttribute("data-i18n-href");
      if (key in dict) {
        el.setAttribute("href", dict[key]);
      }
    });

    document.querySelectorAll("[data-i18n-aria]").forEach((el) => {
      const key = el.getAttribute("data-i18n-aria");
      if (key in dict) {
        el.setAttribute("aria-label", dict[key]);
      }
    });

    document.querySelectorAll(".lang-btn").forEach((btn) => {
      const active = btn.getAttribute("data-lang") === lang;
      btn.classList.toggle("is-active", active);
      btn.setAttribute("aria-pressed", active ? "true" : "false");
    });

    if (persist) {
      try {
        window.localStorage.setItem("melismakit-lang", lang);
      } catch {
        // Ignore storage restrictions in private browsing.
      }
    }
  }

  function detectInitialLang() {
    const params = new URLSearchParams(window.location.search);
    const paramLang = params.get("lang");
    if (paramLang === "en" || paramLang === "zh") {
      return paramLang;
    }
    try {
      const saved = window.localStorage.getItem("melismakit-lang");
      if (saved === "en" || saved === "zh") {
        return saved;
      }
    } catch {
      // Ignore storage restrictions.
    }
    return "zh";
  }

  async function copyText(text) {
    if (navigator.clipboard && window.isSecureContext) {
      try {
        await navigator.clipboard.writeText(text);
        return;
      } catch {
        // Fall through to execCommand fallback if clipboard permission is blocked.
      }
    }
    const ta = document.createElement("textarea");
    ta.value = text;
    ta.setAttribute("readonly", "");
    ta.style.position = "fixed";
    ta.style.top = "-9999px";
    document.body.appendChild(ta);
    ta.select();
    const ok = document.execCommand("copy");
    document.body.removeChild(ta);
    if (!ok) {
      throw new Error("Copy command rejected");
    }
  }

  document.querySelectorAll(".lang-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      const lang = btn.getAttribute("data-lang");
      if (lang && lang !== currentLang) {
        setLanguage(lang, true);
      }
    });
  });

  const copyBtn = document.getElementById("copy-spm");
  const snippetEl = document.getElementById("spm-snippet");

  if (copyBtn && snippetEl) {
    copyBtn.addEventListener("click", async () => {
      const dict = COPY[currentLang];
      try {
        await copyText(snippetEl.textContent.trim());
        copyBtn.textContent = dict["install.copied"];
        copyBtn.classList.add("is-copied");
      } catch {
        copyBtn.textContent = dict["install.copyFailed"];
        copyBtn.classList.remove("is-copied");
      }

      if (copyResetTimer) {
        window.clearTimeout(copyResetTimer);
      }
      copyResetTimer = window.setTimeout(() => {
        copyBtn.textContent = COPY[currentLang]["install.copy"];
        copyBtn.classList.remove("is-copied");
      }, 1800);
    });
  }

  const initialLang = detectInitialLang();
  if (initialLang !== "zh") {
    setLanguage(initialLang, false);
  }
})();
