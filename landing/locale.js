function preferredLanguage(languages) {
  for (const tag of languages) {
    const locale = new Intl.Locale(tag);
    if (locale.language === 'zh') return locale.maximize().script === 'Hant' ? 'zh-Hant' : 'zh-Hans';
    if (locale.language === 'ja' || locale.language === 'en') return locale.language;
  }
  return 'en';
}

function setupLanguagePicker(renderPage) {
  const picker = document.querySelector('#language');
  const menu = document.querySelector('#locales');
  const options = Array.from(menu.querySelectorAll('button'));
  const labels = {
    'zh-Hans': { language: '语言', auto: '自动' },
    'zh-Hant': { language: '語言', auto: '自動' },
    en: { language: 'Language', auto: 'Automatic' },
    ja: { language: '言語', auto: '自動' },
  };

  function render() {
    const language = picker.value === 'auto' ? preferredLanguage(navigator.languages) : picker.value;
    const text = labels[language];
    document.documentElement.lang = language;
    menu.setAttribute('aria-label', text.language);
    menu.querySelector('[value=auto]').textContent = text.auto;
    for (const option of options) option.setAttribute('aria-checked', String(option.value === picker.value));
    picker.textContent = options.find(option => option.value === language).textContent;
    picker.setAttribute('aria-label', `${text.language} · ${picker.textContent}`);
    renderPage(language);
  }

  function toggleMenu(open) {
    menu.hidden = !open;
    picker.setAttribute('aria-expanded', String(open));
    if (open) menu.querySelector('[aria-checked=true]').focus({preventScroll: true});
  }

  picker.addEventListener('click', () => toggleMenu(menu.hidden));
  picker.parentElement.addEventListener('keydown', event => {
    const key = event.key;
    if (key === 'Escape' && !menu.hidden) {
      toggleMenu(false);
      picker.focus();
    }
    if (!['ArrowUp', 'ArrowDown', 'Home', 'End'].includes(key)) return;
    event.preventDefault();
    if (menu.hidden) return toggleMenu(true);
    const index = options.indexOf(document.activeElement);
    const delta = key === 'ArrowUp' ? -1 : 1;
    let target = (index + delta + options.length) % options.length;
    if (key === 'Home') target = 0;
    if (key === 'End') target = options.length - 1;
    options[target].focus();
  });
  for (const type of ['pointerdown', 'focusin']) {
    document.addEventListener(type, event => {
      if (!menu.hidden && !picker.parentElement.contains(event.target)) toggleMenu(false);
    });
  }
  for (const option of options) option.addEventListener('click', () => {
    picker.value = option.value;
    toggleMenu(false);
    render();
    picker.focus({preventScroll: true});
    try { localStorage.setItem('relayLanguage', picker.value); } catch {}
  });

  picker.value = 'auto';
  try {
    const saved = localStorage.getItem('relayLanguage');
    if (Object.hasOwn(labels, saved)) picker.value = saved;
  } catch {}
  window.addEventListener('languagechange', render);
  render();
}
