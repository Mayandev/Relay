const translations = {
  "en": {
    title: "Relay · The follow-up inbox for AI coding",
    navigation: "Main navigation",
    policy: "Privacy Policy",
    play: "Play demo",
    pause: "Pause demo",
    preview: "Preview",
    features: "Workflow",
    faq: "FAQ",
    download: "Download",
    heading: "Every chat. ",
    intro: "Relay collects tasks and links from your AI coding chats.",
    arm: "Download for Apple silicon",
    native: "Native macOS app",
    size: "Just ~2 MB to download",
    intel: "Download for Intel",
    light: "Light",
    dark: "Dark",
    pin: "Pinned window",
    featureHeading: "“Remind me to test when this PR merges.”",
    groupTitle: "Review uncertain tasks",
    groupBody: "Check the original wording before accepting. Suggestions stay out of notifications and the mini window. Flag false positives to silence repeats.",
    statusTitle: "Pin your list to the desktop",
    statusBody: "Your list stays above your editor and browser. Open a preview, copy a PR link, or check off a task right there.",
    pinWaiting: "Collapse Waiting while a review is in progress. When it’s time to check, the task returns to your inbox.",
    pinShortcut: "Toggle the pinned window in Relay",
    pinHide: "Collapse waiting tasks",
    pinShow: "Expand waiting tasks",
    resumeTitle: "Pick up where you left off",
    resumeBody: "Click a task to return to Cursor or Codex. For Claude Code or Gemini CLI, copy the resume command from task details and run it in the original project folder.",
    continueQ: "How do I investigate in the original chat?",
    continueA: "Click the arrow on a task to copy a follow-up and return to Cursor or Codex. For Claude Code or Gemini CLI, copy a command to resume. If a compatible CLI and the original folder are available, you can start an investigation from More actions. This uses your account quota.",
    cursorQ: "Can I use Relay with just Cursor?",
    cursorA: "Yes. Relay starts with local rules. For AI summaries, choose Cursor account in Settings → Task summaries. Use an existing Cursor CLI session or sign in with a browser. If you need Node.js, download the matching component there (53–55 MB). Chat monitoring and local rules work immediately.",
    trackingQ: "How do I connect GitHub, GitLab, and Vercel?",
    trackingA: "Install and sign in to gh, glab, or vercel on your Mac. Check installation in Settings → General → Smart follow-up. Relay makes read-only checks of linked GitHub.com PRs, GitLab.com MRs, CI, and Vercel deployments about every five minutes. A ready build still needs your review.",
    privacyQ: "Where does my chat data go?",
    privacyA: "Local rules process chats on your Mac and Relay saves tasks locally. When you enable a model, it receives chat titles, reply excerpts, link labels, and related tasks. This may use your account quota. You can also connect a local model.",
    hooksQ: "How do I start monitoring chats?",
    hooksA: "Choose how to summarize tasks and get reminders in the welcome guide, or skip it. File monitoring starts automatically. To process chats as soon as they end, install a hook in Settings → General. In Codex, also trust Relay’s followup-stop command in Hooks settings.",
    languageQ: "Can I choose a separate language for tasks?",
    languageA: "Relay follows macOS by default. Choose Simplified Chinese, Traditional Chinese, English, or Japanese in Settings → General. When using a model, select a task language under Task summaries and click Apply. This applies to new and updated tasks. Existing text stays in its original language.",
    installGuide: "First launch",
    installQ: "What if Apple can’t verify Relay on first launch?",
    installA: "Relay 0.1.2 is locally signed and hasn’t been notarized by Apple. First check that the download came from the official GitHub release and hasn’t been modified.",
    installDrag: "Open the DMG, drag Relay to Applications, then open Relay from Applications.",
    installDone: "If you see “Relay Not Opened”, click Done.",
    installOpen: "Within an hour of trying to open Relay, go to System Settings → Privacy & Security. Scroll down to Security, click Open Anyway next to Relay, and confirm.",
    installManaged: "If an hour has passed, try opening Relay again, then return to Settings. Your Mac remembers your approval for this version. If the option is missing on a managed Mac, contact your IT administrator.",
    installRelease: "Check the official release",
    installSupport: "Apple Support",
    footer: "Download Relay 0.1.2 ↗",
    next: "One list.",
    story: "Even if several chats mention the same PR, you get one merge check. Once it merges, Relay checks it off and moves testing to your inbox.",
    submitted: "PR opened",
    submittedBody: "Keep it in Waiting with the review link at hand.",
    failed: "CI failed",
    failedBody: "Take the failure back to the original chat.",
    merged: "PR merged",
    mergedBody: "Close the merge check and move QA to your Inbox.",
    sample: "Example",
    mergeTask: "Check if PR #118 was merged",
    waitingResult: "Waiting for CI",
    laterResult: "Waiting for PR #118 to merge",
    testTask: "Check the narrow player layout",
    stepQ: "How do I set a reminder for after a merge?",
    stepA: "Open More actions on a task with a PR or MR link. Choose After merge · Add next step and enter what to check. You can also set reminders for deployments.",
    failedResult: "CI failed · Investigate",
    mergedResult: "Completed automatically",
    nowResult: "Inbox · Open preview",
  },
  "ja": {
    title: "Relay · AI コーディングの受信トレイ",
    navigation: "メインナビゲーション",
    policy: "プライバシーポリシー",
    play: "デモを再生",
    pause: "デモを一時停止",
    preview: "プレビュー",
    features: "仕組み",
    faq: "よくある質問",
    download: "ダウンロード",
    heading: "全チャットを",
    intro: "Relay が AI との開発チャットからタスクとリンクを整理します。",
    arm: "Apple シリコン版",
    native: "macOS ネイティブ",
    size: "ダウンロードは約 2 MB",
    intel: "Intel 版をダウンロード",
    light: "ライト",
    dark: "ダーク",
    pin: "ミニウインドウ",
    featureHeading: "「PR がマージされたら動作確認を知らせて」",
    groupTitle: "提案は後から確認",
    groupBody: "原文を確認してから追加できます。提案は通知やミニウインドウには表示されません。誤検出として登録すると繰り返しを防げます。",
    statusTitle: "タスクを最前面に固定",
    statusBody: "エディタやブラウザに切り替えても、タスクは手元に。プレビューを開く、PR のリンクをコピーする、完了にする。どれも小さなウインドウでできます。",
    pinWaiting: "レビューの間は「待機中」を折りたたんでおけます。確認の時刻になると、タスクは自動で受信トレイに戻ります。",
    pinShortcut: "Relay でミニウインドウを切り替え",
    pinHide: "待機中のタスクを折りたたむ",
    pinShow: "待機中のタスクを表示",
    resumeTitle: "元のチャットを再開",
    resumeBody: "タスクをクリックして Cursor や Codex に戻れます。Claude Code と Gemini CLI は、詳細から再開コマンドをコピーし、元のプロジェクトフォルダで実行できます。",
    continueQ: "元のチャットで調査を続けるには？",
    continueA: "タスクの矢印をクリックすると、依頼文がコピーされて Cursor または Codex が開きます。Claude Code と Gemini CLI では再開コマンドをコピーできます。対応する CLI と元のフォルダがあれば「その他の操作」から直接調査を開始できます。アカウントの利用枠を使います。",
    cursorQ: "Cursor だけでも使えますか？",
    cursorA: "はい。初期設定はローカルルールです。AI で要約するには「設定 → タスクの要約」で「Cursor アカウント」を選び、Cursor CLI またはブラウザでログインします。対応する Node.js が必要な場合はここでダウンロードできます（約 53〜55 MB）。監視とローカルルールはすぐに使えます。",
    trackingQ: "GitHub、GitLab、Vercel と連携するには？",
    trackingA: "Mac で公式 CLI の gh、glab、vercel にログインします。「設定 → 一般 → 自動フォローアップ」でインストール状況を確認できます。約 5 分ごとに GitHub.com の PR、GitLab.com の MR、CI、Vercel のデプロイを読み取り専用で確認します。準備完了後の動作確認は手動です。",
    privacyQ: "チャットの内容はどこに送信されますか？",
    privacyA: "ローカルルールは Mac 上で処理し、タスクも Mac に保存します。モデルを有効にすると、チャットのタイトル、返信の抜粋、リンク名、関連タスクが選択したサービスに送られ、アカウントの利用枠を使います。ローカルモデルにも接続できます。",
    hooksQ: "新しいチャットを監視するには？",
    hooksA: "初回ガイドで要約方法と通知を選べます。スキップしてもファイル監視は自動で始まります。チャット終了時にすぐ整理するには「設定 → 一般」でフックを追加します。Codex は Hooks 設定で Relay の followup-stop コマンドを信頼してください。",
    languageQ: "タスクの言語を別に選べますか？",
    languageA: "初期設定では macOS の言語に従います。「設定 → 一般」で簡体字中国語、繁体字中国語、英語、日本語を選べます。モデルを使う場合は「タスクの要約」で生成言語を選び「適用」をクリックします。以後作成または更新されるタスクに適用され、既存の文章は元の言語で残ります。",
    installGuide: "初回起動ガイド",
    installQ: "初回起動時に Apple が Relay を検証できないと表示されたら？",
    installA: "Relay 0.1.2 はローカル署名で、Apple の公証を受けていません。公式 GitHub リリースから入手したファイルで、改変されていないことをご確認ください。",
    installDrag: "DMG を開き、Relay を「アプリケーション」にドラッグして、そこから起動します。",
    installDone: "Relay を開けなかったという警告が表示されたら「完了」をクリックします。",
    installOpen: "起動を試みてから 1 時間以内に「システム設定」→「プライバシーとセキュリティ」を開きます。「セキュリティ」までスクロールし、Relay の横の「このまま開く」をクリックして確認します。",
    installManaged: "1 時間以上経った場合は、もう一度 Relay を開いてから設定に戻ってください。許可はこのバージョンについて Mac に保存されます。管理対象の Mac でこの項目が表示されない場合は、IT 管理者にお問い合わせください。",
    installRelease: "公式リリースを確認",
    installSupport: "Apple サポート",
    footer: "Relay 0.1.2 をダウンロード ↗",
    next: "ひとつのリストに",
    story: "複数のチャットで同じ PR が話題になっても、マージ確認は一件だけ。マージ後は自動で完了になり、動作確認が受信トレイに移ります。",
    submitted: "PR を作成",
    submittedBody: "待機中のまま、レビューリンクをすぐにコピー。",
    failed: "CI が失敗",
    failedBody: "元のチャットに戻って原因を調査。",
    merged: "マージが完了",
    mergedBody: "マージ確認は自動で完了し、動作確認が受信トレイへ。",
    sample: "例",
    mergeTask: "PR #118 のマージを確認",
    waitingResult: "CI の結果待ち",
    laterResult: "PR #118 のマージ待ち",
    testTask: "狭い画面で再生バーを確認",
    stepQ: "マージ後にリマインドするには？",
    stepA: "PR または MR のリンクがあるタスクの「その他の操作」で「マージ後にリマインド」を選び、確認内容を入力します。デプロイの準備完了も指定できます。",
    failedResult: "CI 失敗 · 要調査",
    mergedResult: "自動で完了",
    nowResult: "受信トレイ · プレビューを開く",
  },
  "zh-Hant": {
    title: "Relay · AI 程式開發的個人工作收件匣",
    navigation: "主要導覽",
    policy: "隱私權政策",
    play: "播放示範",
    pause: "暫停示範",
    preview: "應用程式預覽",
    features: "工作流程",
    faq: "常見問題",
    download: "下載",
    heading: "所有對話，",
    intro: "Relay 整理 AI 開發對話裡的待辦事項和連結。",
    arm: "下載 Apple 晶片版",
    native: "原生 macOS 應用程式",
    size: "安裝檔僅約 2 MB",
    intel: "下載 Intel 版",
    light: "淺色",
    dark: "深色",
    pin: "置頂小視窗",
    featureHeading: "「PR 合併後，提醒我驗收」",
    groupTitle: "存疑的先放進建議",
    groupBody: "對照原文再決定是否採納。建議不會跳出通知，也不會擠進桌面小視窗。標示誤報後，相同事項會被過濾。",
    statusTitle: "把待辦釘在桌面上",
    statusBody: "切換到編輯器或瀏覽器，小視窗依然在最上層。開啟預覽、複製 PR 連結，做完一項就勾掉。",
    pinWaiting: "等候審查時，先收合「等待中」。到了檢查時間，任務會自動回到待處理。",
    pinShortcut: "在 Relay 中切換置頂小視窗",
    pinHide: "收合等待中的任務",
    pinShow: "展開等待中的任務",
    resumeTitle: "回到原來的對話",
    resumeBody: "點選任務回到 Cursor 或 Codex。使用 Claude Code 或 Gemini CLI 時，可在詳細資訊裡複製恢復指令，到原專案目錄執行。",
    continueQ: "如何接續原對話排查？",
    continueA: "點選待辦事項右側的箭頭，複製跟進內容並回到 Cursor 或 Codex。Claude Code 和 Gemini CLI 可複製續聊指令。若有相容的命令列工具及原專案目錄，可從「更多操作」直接發起排查，使用對應帳號額度。",
    cursorQ: "只用 Cursor 可以嗎？",
    cursorA: "可以。首次開啟預設使用本機規則。想用模型摘要，在「設定 → 待辦摘要」選擇 Cursor 帳號，沿用 Cursor CLI 登入狀態或在瀏覽器授權。若本機缺少相容的 Node.js，點選「下載元件」即可安裝（約 53–55 MB）。對話監聽和本機規則可直接使用。",
    trackingQ: "如何連接 GitHub、GitLab 和 Vercel？",
    trackingA: "在 Mac 上安裝並登入對應的官方命令列工具 gh、glab 或 vercel。在「設定 → 一般 → 智慧跟進」查看安裝狀況。Relay 約每 5 分鐘以唯讀方式檢查相關 GitHub.com PR、GitLab.com MR、CI 和 Vercel 部署。就緒後仍需人工驗收。",
    privacyQ: "對話內容會傳到哪裡？",
    privacyA: "本機規則在 Mac 上處理可讀取的對話，清單儲存在本機。啟用模型後，Relay 會將標題、回覆片段、連結標籤和相關待辦事項傳給所選服務，使用對應帳號額度。也可以連接本機模型服務。",
    hooksQ: "如何開始監聽新對話？",
    hooksA: "首次開啟會顯示使用指南，可選擇整理方式和提醒，也可略過。檔案監聽會自動啟動。若要在對話結束時立即整理，可在「設定 → 一般」安裝對應的結束 Hook。Codex 使用者還需在用戶端的 Hooks 設定中信任 Relay 的 followup-stop 指令。",
    languageQ: "如何切換語言？",
    languageA: "Relay 預設跟隨 macOS，支援簡體中文、繁體中文、英文和日文。在「設定 → 一般」更改介面語言。使用模型時，可在「待辦摘要」單獨選擇生成語言並點選「套用」。新產生或更新的待辦事項會使用所選語言，既有內容保留原文。",
    installGuide: "首次開啟指南",
    installQ: "Apple 無法驗證 Relay，怎麼辦？",
    installA: "Relay 0.1.2 使用本機簽署，尚未經過 Apple 公證。請先確認安裝檔來自官方 GitHub Release 且未遭修改。",
    installDrag: "打開 DMG，將 Relay 拖進「應用程式」，再從「應用程式」打開 Relay。",
    installDone: "如果看到無法打開 Relay 的提示，請按「完成」。",
    installOpen: "嘗試打開後的一小時內，前往「系統設定 → 隱私權與安全性」，向下捲動至「安全性」，找到 Relay，按「強制打開」並依提示確認。",
    installManaged: "超過一小時，請再嘗試打開一次 Relay，然後回到設定。確認後，這台 Mac 會記住你對此版本的許可。如果是公司管理的 Mac 且找不到這個選項，請聯絡 IT 管理員。",
    installRelease: "核對官方安裝檔",
    installSupport: "Apple 支援文件",
    footer: "下載 Relay 0.1.2 ↗",
    next: "一張清單",
    story: "幾段對話提到同一個 PR，清單裡只記一項合併確認。合併後，Relay 自動勾選這一項，將驗收移到待處理。",
    submitted: "PR 已提交",
    submittedBody: "先放進等待中，隨時複製審查連結。",
    failed: "CI 失敗",
    failedBody: "回到原對話，帶著失敗資訊繼續排查。",
    merged: "PR 已合併",
    mergedBody: "自動勾選合併確認，把驗收移到待處理。",
    sample: "範例",
    mergeTask: "確認 PR #118 是否已合併",
    waitingResult: "等待 CI 檢查",
    laterResult: "等待 PR #118 合併",
    testTask: "驗收窄螢幕播放列",
    stepQ: "怎樣設定合併後提醒？",
    stepA: "在有 PR 或 MR 連結的待辦事項右側點選「更多操作」，選擇「合併後提醒我」，寫下要驗收的內容。部署就緒也支援同樣的設定。",
    failedResult: "CI 失敗 · 需要排查",
    mergedResult: "已自動完成",
    nowResult: "待處理 · 開啟預覽",
  },
};

const previews = document.querySelectorAll('.stage [data-theme]');
const pinPreview = document.querySelector('.mini-window img');
const pinToggle = document.querySelector('.mini-window button');
const modes = document.querySelectorAll('[data-mode]');
const labels = document.querySelectorAll('[data-text]');
const original = {navigation: '主要导航', play: '播放演示', pause: '暂停演示', failedResult: 'CI 失败 · 需要排查', mergedResult: '已自动完成', nowResult: '待处理 · 打开预览', pinHide: '折叠等待中的任务', pinShow: '展开等待中的任务'};
for (const node of labels) original[node.dataset.text] = node.textContent;
translations['zh-Hans'] = original;

function screenshot(mode, suffix = '.webp') {
  const language = document.documentElement.lang;
  return (language === 'zh-Hans' ? '' : language + '-') + mode + suffix;
}

function showPreview(mode) {
  for (const control of modes) control.setAttribute('aria-pressed', String(control.dataset.mode === mode));
  for (const image of previews) {
    const active = image.dataset.theme === mode;
    image.setAttribute('aria-hidden', String(!active));
    if (active) image.id = 'window';
    else image.removeAttribute('id');
  }
}

function loadTheme(image) {
  const theme = image.dataset.theme;
  const large = screenshot(theme, '-1720.webp');
  if (image.getAttribute('src') === large) return;
  image.srcset = [800, 920, 1720].map(width => `${screenshot(theme, `-${width}.webp`)} ${width}w`).join(', ');
  image.src = large;
}

function showPinned(expanded) {
  const text = translations[document.documentElement.lang];
  pinPreview.src = screenshot(expanded ? 'pin' : 'pin-folded');
  pinPreview.alt = 'Relay · ' + text.pin;
  pinPreview.height = expanded ? 478 : 402;
  pinToggle.setAttribute('aria-expanded', String(expanded));
  pinToggle.title = expanded ? text.pinHide : text.pinShow;
  pinToggle.setAttribute('aria-label', pinToggle.title);
}

pinToggle.addEventListener('click', () => showPinned(pinToggle.getAttribute('aria-expanded') !== 'true'));

const demo = document.querySelector('.simulation');
const steps = Array.from(document.querySelectorAll('[data-step]'));
const playback = document.querySelector('#playback');
const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)');
const progress = document.createElement('i');
let autoplay = !reduceMotion.matches;
let visible = false;
let animation;

function updatePlayback() {
  const text = translations[document.documentElement.lang];
  playback.title = autoplay ? text.pause : text.play;
  playback.setAttribute('aria-label', playback.title);
  playback.classList.toggle('paused', !autoplay);
  demo.setAttribute('aria-live', autoplay ? 'off' : 'polite');
  if (autoplay && visible && !document.hidden) animation.play();
  else animation.pause();
}

function showStep(step) {
  const text = translations[document.documentElement.lang];
  for (const button of steps) button.setAttribute('aria-pressed', String(button.dataset.step === step));
  demo.dataset.state = step;
  document.querySelector('#result').textContent = text[step + 'Result'];
  document.querySelector('#next-result').textContent = step === 'merged' ? text.nowResult : text.laterResult;
  const index = steps.findIndex(button => button.dataset.step === step);
  if (progress.parentElement !== steps[index]) {
    animation?.cancel();
    steps[index].append(progress);
    animation = progress.animate([{transform: 'scaleX(0)'}, {transform: 'scaleX(1)'}], 4500);
    animation.onfinish = () => showStep(steps[(index + 1) % steps.length].dataset.step);
  }
  updatePlayback();
}

for (const button of steps) button.addEventListener('click', () => {
  showStep(button.dataset.step);
  animation.currentTime = 0;
});
playback.hidden = false;
playback.addEventListener('click', () => {
  autoplay = !autoplay;
  updatePlayback();
});
reduceMotion.addEventListener('change', () => {
  autoplay = !reduceMotion.matches;
  updatePlayback();
});
document.addEventListener('visibilitychange', updatePlayback);
new IntersectionObserver(([entry]) => {
  entry.target.classList.toggle('active', entry.isIntersecting);
}).observe(document.querySelector('.light'));
new IntersectionObserver(([entry]) => {
  visible = entry.intersectionRatio >= .4;
  updatePlayback();
}, {threshold: .4}).observe(demo);

function translateLabels(text) {
  for (const node of labels) node.textContent = text[node.dataset.text];
  document.querySelector('meta[name="description"]').content = `${text.native} · ${text.size} — ${text.intro}`;
}

function renderLanguage(language) {
  const text = translations[language];
  translateLabels(text);
  const region = { 'zh-Hans': 'zh-cn', 'zh-Hant': 'zh-tw', en: 'en-us', ja: 'ja-jp' }[language];
  document.querySelector('#apple-support').href = 'https://support.apple.com/' + region + '/guide/mac-help/mh40616/mac';
  document.querySelector('nav').setAttribute('aria-label', text.navigation);
  document.querySelector('.switch').setAttribute('aria-label', text.preview);
  showStep(demo.dataset.state);
  for (const image of previews) {
    const theme = image.dataset.theme;
    if (image.hasAttribute('src')) loadTheme(image);
    image.alt = `Relay · ${text[theme]} · ${text.testTask} · ${text.mergeTask}`;
  }
  showPinned(pinToggle.getAttribute('aria-expanded') === 'true');
}

const lightPreview = document.querySelector('[data-theme=light]');
const themeObserver = new IntersectionObserver(([entry]) => {
  if (!entry.isIntersecting) return;
  loadTheme(lightPreview);
  themeObserver.disconnect();
});
themeObserver.observe(document.querySelector('.switch'));
for (const button of modes) button.addEventListener('click', () => {
  loadTheme(lightPreview);
  showPreview(button.dataset.mode);
});
setupLanguagePicker(renderLanguage);

const install = document.querySelector('#install');
document.querySelector('a[href="#install"]').addEventListener('click', () => { install.open = true; });
window.addEventListener('hashchange', () => {
  if (location.hash === '#install') install.open = true;
});
