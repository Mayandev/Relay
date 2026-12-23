(() => {
  if (location.origin !== 'https://relaytodo.pages.dev') return;

  const beacon = document.createElement('script');
  beacon.src = 'https://static.cloudflareinsights.com/beacon.min.js';
  beacon.dataset.cfBeacon = JSON.stringify({ token: '351a44920aac4624b3d467026c104fe8' });
  document.head.append(beacon);

  function trackClick(event) {
    if (!event.isTrusted) return;
    const target = event.target.closest('[data-event], [data-mode], [data-step]');
    if (!target) return;
    if (event.type === 'auxclick' && (event.button !== 1 || !target.matches('a'))) return;

    const { event: action, mode, step } = target.dataset;
    const name = action || (mode ? `preview_${mode}` : `workflow_${step}`);
    const language = document.documentElement.lang;
    fetch(`/events/${name}/${language}`, {
      method: 'POST',
      keepalive: true,
      credentials: 'omit',
      referrerPolicy: 'origin',
    }).catch(() => {});
  }

  document.addEventListener('click', trackClick);
  document.addEventListener('auxclick', trackClick);
})();
