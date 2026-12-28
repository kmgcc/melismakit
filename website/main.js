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

      "hero.titleMain": "原生 Swift",
      "hero.titleSub": "音乐界面组件库",
      "hero.lead": "逐字歌词、流动背景、弹簧控件与 8 种格式解析，支持 macOS 15+、iOS 18+ 与 iPadOS 18+。",
      "hero.ctaGithub": "查看 GitHub",
      "hero.ctaInstall": "快速开始 ↓",
      "hero.metric1Val": "120 Hz",
      "hero.metric1Label": "单条 Metal 管线",
      "hero.metric2Val": "6 个模块",
      "hero.metric2Label": "按需独立链接",
      "hero.metric3Val": "零依赖",
      "hero.metric3Label": "AGPL-3.0 开源",

      "showcase.title": "动效与细节",
      "showcase.desc": "Core Text 排版与单条 Metal 管线统一绘制，跟随屏幕刷新率（最高 120 Hz）。",
      "showcase.playbackAlt": "MelismaKit 两首曲目的并排动态播放预览，展示逐字扫亮、对唱分列、中文翻译、流动背景与景深模糊",
      "showcase.wordAlt": "活跃行逐字扫亮与对唱分列",
      "showcase.wordTitle": "逐字扫亮与对唱",
      "showcase.wordText": "支持平滑逐字扫亮、左右对唱分列与多语种翻译。",
      "showcase.rubyAlt": "主文本上方的日文 Ruby 注音与罗马音",
      "showcase.rubyTitle": "Ruby 注音与罗马音",
      "showcase.rubyText": "支持日文振假名、逐字罗马音与 RTL 文本排版。",
      "showcase.interludeAlt": "演唱间隙的间奏三点呼吸指示",
      "showcase.interludeTitle": "间奏呼吸指示",
      "showcase.interludeText": "演唱间隙展示三点呼吸节拍，随乐句自动展开与收起。",
      "showcase.glowAlt": "长音节重音上浮、辉光与伴唱",
      "showcase.glowTitle": "长音辉光与伴唱",
      "showcase.glowText": "长音节触发上浮辉光，伴唱行按时间轴独立展开。",
      "showcase.backdropAlt": "MelismaBackground 三种不同配色封面的实时 Metal 流动背景效果",
      "showcase.backdropTitle": "流动封面背景",
      "showcase.backdropText": "提取封面主色经 Metal 实时混合，支持音频律动与暂停停帧。",
      "showcase.controlsAlt": "MelismaControls 播放、暂停形变与上一曲、下一曲三箭头接力动画演示",
      "showcase.controlsTitle": "弹簧播放控件",
      "showcase.controlsText": "播放暂停形变与三箭头切歌动效，由 Core Animation 驱动。",

      "modules.title": "六个独立模块",
      "modules.desc": "按需链接，零第三方依赖，不发起网络请求，全部附带 PrivacyInfo.xcprivacy。",
      "modules.kitDesc": "逐字歌词计时、Core Text 排版、Metal 渲染与三端视图。",
      "modules.modelDesc": "格式无关的歌词值模型与元数据，仅依赖 Foundation。",
      "modules.formatsDesc": "TTML、LRC、YRC、QRC 等 8 种格式的解析、修复与转换。",
      "modules.bgDesc": "封面驱动的流动渐变背景视图与可复用 Metal 渲染通道。",
      "modules.controlsDesc": "播放暂停形变按钮、切歌接力按钮与三键控制条。",
      "modules.stageDesc": "将背景与歌词合入单块 Metal 画布与单条命令流绘制。",
      "modules.kitHref": `${REPO}/Documentation/LYRICS.md`,
      "modules.modelHref": `${REPO}/Documentation/MODEL.md`,
      "modules.formatsHref": `${REPO}/Documentation/FORMATS.md`,
      "modules.bgHref": `${REPO}/Documentation/BACKGROUND.md`,
      "modules.controlsHref": `${REPO}/Documentation/CONTROLS.md`,
      "modules.stageHref": `${REPO}/Documentation/STAGE.md`,

      "install.title": "安装与说明",
      "install.desc": "通过 Swift Package Manager 接入，需 Swift 6.1+（Xcode 16.3+）。",
      "install.copy": "复制",
      "install.copied": "已复制",
      "install.copyFailed": "复制失败",
      "install.gettingStarted": "快速开始与接入示例 ↗",
      "install.gettingStartedHref": `${REPO}/Documentation/GETTING_STARTED.md`,
      "install.playground": "MelismaPlayground 示例 ↗",
      "install.playgroundHref": `${REPO}/Examples/MelismaPlayground/README.md`,
      "install.limit1Term": "需要 Metal 环境",
      "install.limit1Desc": "歌词与背景无 CPU 回退；纯格式解析可单独引入 MelismaFormats。",
      "install.limit2Term": "A14 / M1 以上支持完整混色",
      "install.limit2Desc": "画布内 Plus Lighter 混色需 Apple GPU family 7，旧机型自动近似。",
      "install.limit3Term": "早期开发阶段",
      "install.limit3Desc": "1.x 遵循 SemVer，持续维护中，欢迎反馈问题或参与贡献。",

      "projects.title": "使用案例",
      "projects.muciDesc": "macOS 原生本地音乐播放器，使用 MelismaKit 驱动歌词、背景与播放控件。",
      "projects.meloxDesc": "iOS 与 macOS 第三方网易云音乐客户端，双端集成逐字歌词渲染。",
      "projects.wavesDesc": "音频频谱可视化组件，支持 Swift 与 Web，可与 MelismaKit 搭配使用。",
      "projects.website": "网站 ↗",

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
      "footer.amllSuffix": " 与社区贡献者），在 Apple 平台上以原生 Swift 与 Metal 重新实现。",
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

      "hero.titleMain": "Native Swift",
      "hero.titleSub": "Music UI Toolkit",
      "hero.lead": "Word-timed lyrics, fluid artwork backdrops, spring controls, and 8-format lyric parsing for macOS 15+, iOS 18+, and iPadOS 18+.",
      "hero.ctaGithub": "View on GitHub",
      "hero.ctaInstall": "Quick Start ↓",
      "hero.metric1Val": "120 Hz",
      "hero.metric1Label": "Metal pipeline",
      "hero.metric2Val": "6 Modules",
      "hero.metric2Label": "Link by product",
      "hero.metric3Val": "Zero Deps",
      "hero.metric3Label": "AGPL-3.0",

      "showcase.title": "Rendering & Motion",
      "showcase.desc": "Core Text layout and a unified Metal pipeline running at the display refresh rate, up to 120 Hz.",
      "showcase.playbackAlt": "Side-by-side animated playback preview of MelismaKit showing word-level sweep, duet alignment, translations, fluid backdrop, and depth-of-field blur",
      "showcase.wordAlt": "Word sweep highlight and duet alignment",
      "showcase.wordTitle": "Word Sweep & Duet",
      "showcase.wordText": "Continuous word sweep, duet split alignment, and translations.",
      "showcase.rubyAlt": "Japanese Ruby annotations and romanization above primary text",
      "showcase.rubyTitle": "Ruby & Romanization",
      "showcase.rubyText": "Japanese furigana, word-aligned romanization, and RTL layout.",
      "showcase.interludeAlt": "Three-dot interlude breathing indicator",
      "showcase.interludeTitle": "Interlude Indicator",
      "showcase.interludeText": "Three-dot breathing cue during instrumental breaks.",
      "showcase.glowAlt": "Long-syllable emphasis float, glow, and background vocals",
      "showcase.glowTitle": "Emphasis Glow & Backing",
      "showcase.glowText": "Long syllables lift and glow; background vocals animate independently.",
      "showcase.backdropAlt": "Three live Metal MelismaBackground fluid renders generated from distinct artwork palettes",
      "showcase.backdropTitle": "Fluid Artwork Backdrop",
      "showcase.backdropText": "Real-time Metal fluid gradients from cover art with audio energy reactivity.",
      "showcase.controlsAlt": "Animated demonstration of MelismaControls play/pause morphing and three-arrow skip relay",
      "showcase.controlsTitle": "Spring Transport Controls",
      "showcase.controlsText": "Morphing play/pause and relay skip buttons driven by Core Animation.",

      "modules.title": "Six Public Modules",
      "modules.desc": "Link only what you need. Zero third-party dependencies, no network requests, and PrivacyInfo.xcprivacy included.",
      "modules.kitDesc": "Word-timed lyrics layout, Metal rendering, and SwiftUI/AppKit/UIKit views.",
      "modules.modelDesc": "Format-agnostic lyric value types and metadata on Foundation.",
      "modules.formatsDesc": "Parsing, repair, merging, and conversion across 8 lyric formats.",
      "modules.bgDesc": "Artwork-driven fluid backdrop views and reusable Metal render pass.",
      "modules.controlsDesc": "Morphing play/pause, three-arrow skip controls, and transport bar.",
      "modules.stageDesc": "Composites backdrop and lyrics in one Metal layer and command stream.",
      "modules.kitHref": `${REPO}/Documentation/en/LYRICS.md`,
      "modules.modelHref": `${REPO}/Documentation/en/MODEL.md`,
      "modules.formatsHref": `${REPO}/Documentation/en/FORMATS.md`,
      "modules.bgHref": `${REPO}/Documentation/en/BACKGROUND.md`,
      "modules.controlsHref": `${REPO}/Documentation/en/CONTROLS.md`,
      "modules.stageHref": `${REPO}/Documentation/en/STAGE.md`,

      "install.title": "Installation",
      "install.desc": "Add via Swift Package Manager with Swift 6.1+ (Xcode 16.3+).",
      "install.copy": "Copy",
      "install.copied": "Copied",
      "install.copyFailed": "Copy failed",
      "install.gettingStarted": "Getting Started & Examples ↗",
      "install.gettingStartedHref": `${REPO}/Documentation/en/GETTING_STARTED.md`,
      "install.playground": "MelismaPlayground App ↗",
      "install.playgroundHref": `${REPO}/Examples/MelismaPlayground/README.en.md`,
      "install.limit1Term": "Metal required",
      "install.limit1Desc": "Lyrics and backdrop views have no CPU fallback; link MelismaFormats alone for pure parsing.",
      "install.limit2Term": "Apple GPU family 7 for full blending",
      "install.limit2Desc": "In-canvas Plus Lighter blending in MelismaStage requires A14 / M1 or newer; older GPUs approximate.",
      "install.limit3Term": "Early-stage project",
      "install.limit3Desc": "1.x follows SemVer and is maintained independently. Feedback, issues, and contributions are welcome.",

      "projects.title": "Used By",
      "projects.muciDesc": "Native local music player for macOS powered by MelismaKit for lyrics, backdrops, and controls.",
      "projects.meloxDesc": "Native third-party NetEase Cloud Music client for iOS and macOS with word-timed lyrics.",
      "projects.wavesDesc": "Audio spectrum visualizer for Swift and the web, built to pair alongside MelismaKit.",
      "projects.website": "Website ↗",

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
      "footer.amllSuffix": " and contributors), reimplemented natively for Apple platforms in Swift and Metal.",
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
