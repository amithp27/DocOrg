/* Design-only click-through. Every record is fictional; all state is ephemeral. */
(() => {
  'use strict';
  const params = new URLSearchParams(window.location.search);
  const embed = params.get('embed') === '1';
  if (embed) document.body.classList.add('embed');
  const screens = ['wallet', 'identity', 'trips', 'trip', 'review', 'share', 'settings', 'profile'];
  const screen = screens.includes(params.get('screen')) ? params.get('screen') : 'wallet';
  const view = document.getElementById('screen-content');
  const dialog = document.getElementById('action-dialog');
  const toast = document.getElementById('toast');
  const esc = value => String(value).replace(/[&<>"']/g, c => ({ '&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;' }[c]));
  const path = name => `?screen=${name}${embed ? '&embed=1' : ''}`;
  const paths = {
    wallet:'M3 5h14a2 2 0 0 1 2 2v11H5a2 2 0 0 1-2-2V5Zm0 0V4a2 2 0 0 1 2-2h11v3M15 10h5v5h-5a2.5 2.5 0 0 1 0-5Z',
    trips:'M3 7h18v13H3V7Zm5 0V4h8v3M8 7v13M16 7v13',
    settings:'M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8Zm-2-5h4l.6 2.2 2 .9 2-.7 2 3.5-1.5 1.6.1 2.3 1.4 1.5-2 3.5-2.1-.6-1.9 1-.6 2.1h-4l-.6-2.2-1.9-.9-2.1.6-2-3.5 1.5-1.6-.1-2.3-1.4-1.5 2-3.5 2.1.6 1.9-1L10 3Z',
    id:'M3 5h18v14H3V5Zm4 4v3m-2 3c.5-2 3.5-2 4 0m4-6h5m-5 3h5m-5 3h3',
    review:'M7 3h10v3H7V3Zm-2 2H3v16h18V5h-2M7 11l2 2 4-4m-6 8h10',
    share:'M12 16V3m-4 4 4-4 4 4M5 11H3v10h18V11h-2',
    search:'m16 16 5 5M10 3a7 7 0 1 0 0 14 7 7 0 0 0 0-14Z',
    plus:'M12 5v14M5 12h14', chevron:'m9 5 7 7-7 7', back:'m15 5-7 7 7 7', down:'m6 9 6 6 6-6',
    device:'M7 2h10v20H7V2Zm4 17h2', cloud:'M6 18h12a4 4 0 0 0 .5-8 6.5 6.5 0 0 0-12-2A5 5 0 0 0 6 18Z',
    both:'M4 15a4 4 0 0 1 1-7 6 6 0 0 1 11-1 4 4 0 0 1 4 6M8 12h8v10H8V12Zm3 7h2',
    check:'m5 12 4 4L19 6', star:'m12 3 2.8 5.8 6.4.9-4.6 4.5 1.1 6.4-5.7-3-5.7 3 1.1-6.4-4.6-4.5 6.4-.9L12 3Z',
    eye:'M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12Zm10-3a3 3 0 1 0 0 6 3 3 0 0 0 0-6Z',
    eyeOff:'m3 3 18 18M10 5h2c6 0 10 7 10 7s-2 3-5 5M6 6c-3 2-4 6-4 6s4 7 10 7h2m-4-9 4 4',
    copy:'M8 8h13v13H8V8Zm8-4V2H2v14h2', lock:'M5 10h14v11H5V10Zm3 0V6a4 4 0 0 1 8 0v4m-4 5v2',
    info:'M12 10v7m0-10v.1M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Z',
    download:'M12 3v12m-4-4 4 4 4-4M4 17v4h16v-4', clock:'M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm0 5v5l3 2',
    file:'M5 2h9l5 5v15H5V2Zm9 0v6h5M8 12h8m-8 4h6', plane:'m2 13 8-3 1-7h2l1 7 8 3v2l-8-1-1 6h-2l-1-6-8 1v-2Z',
    bed:'M3 18v-8h18v8M3 14h18M6 10V6h12v4M3 18v3m18-3v3',
    portrait:'M12 4a4 4 0 1 0 0 8 4 4 0 0 0 0-8ZM4 22v-3a8 8 0 0 1 16 0v3',
    link:'m10 14 4-4m-6 5-2 2a4 4 0 0 1-6-6l5-5a4 4 0 0 1 6 0m2-1 2-2a4 4 0 0 1 6 6l-5 5a4 4 0 0 1-6 0',
    more:'M5 12h.1m6.9 0h.1m6.9 0h.1', key:'M14 10a5 5 0 1 0-4 4l4 4h3v3h4v-4l-7-7Z',
    calendar:'M4 5h16v16H4V5Zm3-3v6m10-6v6M4 10h16', card:'M2 5h20v14H2V5Zm0 5h20m-16 5h4',
    shield:'m12 2 9 4v6c0 5-9 10-9 10S3 17 3 12V6l9-4Zm-4 10 3 3 5-6',
    folder:'M2 6h8l2 3h10v12H2V6Z', fingerprint:'M7 16v-5a5 5 0 0 1 10 0v5m-6 4v-9a1 1 0 0 1 2 0v6m-10-3v-3a9 9 0 0 1 18 0v2m-17 5v-2m15 2v-2'
  };
  function icon(name, cls = '') { return `<svg viewBox="0 0 24 24" aria-hidden="true" class="${cls}"><path d="${paths[name] || paths.file}"/></svg>`; }
  const state = { template:'passport', side:0, filter:'all', search:'', leases:new Map(), offlineAll:false, reviewSaved:false, reviewManual:false, reviewNumber:'DEMO-PASSPORT-OOO1', reviewHolder:'SAMPLE HOLDER', reviewAck:false, shareMode:'masked', sharePrepared:false, account:null, drive:false, profileName:'Alex Example' };
  const bulk = params.get('mode') === 'bulk';
  const templates = {
    passport:{ title:'Passport', label:'PASSPORT', number:'DEMO-PASSPORT-0001', side:['Photo page','Other page'], titleField:'Document number', source:'Passport copy — Demo', type:'passport', storage:'This device only', numberLabel:'Document number' },
    aadhaar:{ title:'Aadhaar', label:'AADHAAR COPY', number:'DEMO-AADHAAR-NOT-VALID', side:['Front','Back'], titleField:'Aadhaar identifier', source:'Aadhaar copy — Demo', type:'aadhaar', storage:'On device & Drive', numberLabel:'Aadhaar identifier' },
    pan:{ title:'Tax PAN', label:'TAX PAN COPY', number:'DEMO-TAX-PAN-NOT-VALID', side:['Front','Attachment'], titleField:'Tax PAN identifier', source:'Tax PAN copy — Demo', type:'pan', storage:'On device & Drive', numberLabel:'Tax PAN identifier' },
    licence:{ title:'Driving licence', label:'DRIVING LICENCE COPY', number:'DEMO-DL-NOT-VALID', side:['Front','Back'], titleField:'Licence number', source:'Driving licence — Demo', type:'licence', storage:'This device only', numberLabel:'Licence number' }
  };
  const travelItems = {
    ticket:{title:'Flight ticket — Demo',label:'FLIGHT TICKET',number:'DEMO-TICKET-NOT-VALID',artIcon:'plane'},
    visa:{title:'Visa copy — Demo',label:'VISA COPY',number:'DEMO-VISA-NOT-VALID',artIcon:'file'},
    booking:{title:'Stay booking — Demo',label:'STAY BOOKING',number:'DEMO-BOOKING-NOT-VALID',artIcon:'bed'}
  };
  const travelItem = travelItems[params.get('item')] || null;
  const descriptions = {
    wallet:{ title:'A wallet, not a filing cabinet.', description:'Personal documents get a place of their own. Clear titles and quiet storage labels do the work.', hints:['Search names and tags or try a type filter.','Open an identity template. Every source starts concealed.','Favorites stay inside Wallet.'] },
    identity:{ title:'Private until you ask.', description:'A familiar card shape, a concealed source, and separate actions for the detail you actually need.', hints:['Try Passport, Aadhaar, Tax PAN or Driving licence.','Reveal a field or the source after a simulated presence check.','Details re-hide after 30 foreground seconds or immediately on background.'] },
    trips:{ title:'Everything for the journey.', description:'One calm place for a trip’s documents. Offline readiness is a count with a meaning, not a vague cloud icon.', hints:['Open Kyoto — Demo.','A passport can be linked without another source copy.','Offline counts describe originals on this device.'] },
    trip:{ title:'A link is not an upload.', description:'Travel documents can sit together while keeping their own storage choices. A local passport stays local.', hints:['Inspect the 3 of 4 offline state.','The passport link exists only on this device.','Try the explicitly simulated offline action.'] },
    review:{ title:'Your words stay in charge.', description:'Manual entry works first. Optional extraction offers a draft to inspect and correct, never an identity verdict.', hints:['Correct the intentionally invalid sample suggestion.','Acknowledge the source before saving the preview.','Skip suggestions and retain a manual path.'] },
    share:{ title:'Choose what leaves.', description:'Original and masked copies are deliberately different choices, with a useful preview before the handoff.', hints:['Compare the two illustration modes.','Original selection asks for simulated local presence.','Preparing and sharing are mock interactions only.'] },
    settings:{ title:'Local by default. Cloud by choice.', description:'Local use needs no login. Google or Apple sign-in and optional Drive access have separate jobs.', hints:['Open the private profile: it is separate from provider identity.','Connect Drive through a separate simulated consent.','Payment cards are references only: bank, nickname, last four and expiry.'] },
    profile:{ title:'Yours, beyond a sign-in.', description:'A private wallet profile stays separate from Google or Apple account details and from the fields on your IDs.', hints:['The default profile is Alex Example, with an invalid sample email.','Profile edits never silently rewrite document fields.','All profile content here is fictional and temporary.'] }
  };
  function status(kind, label) { return `<span class="residency">${icon(kind)}<span>${label}</span></span>`; }
  function notify(message) {
    clearTimeout(notify.timer); toast.textContent = message; toast.classList.add('show');
    notify.timer = setTimeout(() => toast.classList.remove('show'), 4200);
  }
  let onConfirm = null, lastFocus = null, focusDescriptor = null;
  function matchingControl(descriptor) {
    if (!descriptor?.action) return null;
    return [...view.querySelectorAll('[data-action]')].find(el => Object.entries(descriptor).every(([key,value]) => el.dataset[key] === value));
  }
  function ask(title, description, callback, extra = '', symbol = 'fingerprint', confirm = 'Confirm in preview') {
    lastFocus = document.activeElement;
    focusDescriptor = lastFocus?.dataset ? {...lastFocus.dataset} : null;
    if (lastFocus?.name) focusDescriptor = {name:lastFocus.name,value:lastFocus.value};
    if (screen === 'identity' || screen === 'profile') hideSensitive();
    document.getElementById('dialog-title').textContent = title;
    document.getElementById('dialog-description').textContent = description;
    document.getElementById('dialog-symbol').innerHTML = icon(symbol);
    document.getElementById('dialog-confirm').textContent = confirm;
    document.getElementById('dialog-extra').innerHTML = extra ? `<div class="dialog-extra">${extra}</div>` : '';
    onConfirm = callback;
    dialog.returnValue = ''; dialog.showModal();
    document.getElementById('dialog-confirm').focus();
  }
  dialog.addEventListener('close', () => {
    const callback = onConfirm; onConfirm = null;
    if (dialog.returnValue === 'confirm' && callback) callback();
    else if (screen === 'share') render(true);
    if (lastFocus?.isConnected) lastFocus.focus();
    else if (focusDescriptor?.name) [...view.querySelectorAll('input[name]')].find(el => el.name === focusDescriptor.name && el.value === focusDescriptor.value)?.focus({preventScroll:true});
    else matchingControl(focusDescriptor)?.focus({preventScroll:true});
  });
  const activeLease = key => (state.leases.get(key) || 0) > performance.now();
  function hideSensitive(update = true) {
    const hadLease = state.leases.size > 0;
    state.leases.clear();
    if (update && hadLease && ['identity','profile'].includes(screen)) render(true);
  }
  function grantLease(key) { state.leases.set(key, performance.now() + 30000); render(true); }
  function sourceArt({ revealed = false, masked = false, share = false } = {}) {
    const t = share && travelItem ? travelItem : templates[state.template];
    return `<div class="document-art ${share ? 'share-art' : ''}" aria-label="${revealed ? 'Revealed fictional source illustration' : masked ? 'Mock masked illustration, not a generated redacted file' : 'Generic concealed source illustration'}">
      <span class="art-label">${esc(t.label)} · DEMO</span>
      <div class="art-content"><div class="portrait-placeholder ${masked ? 'art-mask-photo' : ''}">${icon(t.artIcon || 'portrait')}</div><div class="art-lines">${revealed ? `<div class="art-holder">${t.artIcon ? 'SAMPLE TRAVEL COPY' : 'SAMPLE HOLDER'}</div><div class="art-number">${esc(t.number)}</div><div class="art-holder">Intentionally invalid sample</div>` : `<span class="${masked ? 'mask-region' : ''}"></span><span class="${masked ? 'mask-region short' : ''}"></span><span class="${masked ? 'mask-region' : ''}"></span>`}</div></div>
      <div class="art-bottom">SAMPLE ONLY · ${t.artIcon ? 'NOT VALID FOR TRAVEL' : 'NOT AN ID'} · NO CODES</div>
      ${!revealed && !masked ? `<div class="concealed-stamp">${icon('eyeOff')}<span>Source preview concealed</span></div>` : ''}
    </div>`;
  }
  function wallet() {
    const records = [
      {key:'passport',title:'Passport',sub:'Travel · Demo',kind:'device',where:'This device only',favorite:true},
      {key:'aadhaar',title:'Aadhaar',sub:'Identity · Demo',kind:'both',where:'Device & Drive',favorite:false},
      {key:'pan',title:'Tax PAN',sub:'Identity · Demo',kind:'both',where:'Device & Drive',favorite:false},
      {key:'licence',title:'Driving licence',sub:'Identity · Demo',kind:'device',where:'This device only',favorite:true}
    ].filter(r => (state.filter !== 'favorites' || r.favorite) && (state.filter !== 'travel' || r.key === 'passport') && `${r.title} ${r.sub}`.toLowerCase().includes(state.search.toLowerCase()));
    return `<div class="page"><div class="heading-row"><div><p class="eyebrow">A LITTLE CLOSER</p><h1 class="page-heading">Your wallet.</h1></div><a href="${path('review')}" class="icon-button filled" aria-label="Add a document in the design preview">${icon('plus')}</a></div>
      <label class="search-box">${icon('search')}<span class="visually-hidden">Search fictional document names and tags</span><input id="wallet-search" type="search" placeholder="Search names or tags" autocomplete="off" value="${esc(state.search)}"></label>
      <div class="filter-row" aria-label="Wallet filters">${[['all','All documents'],['identity','IDs'],['travel','Travel'],['favorites','Favorites']].map(([id,label]) => `<button class="chip ${state.filter === id ? 'selected' : ''}" data-action="filter" data-filter="${id}" aria-pressed="${state.filter === id}">${id === 'favorites' ? icon('star') : ''}${label}</button>`).join('')}</div>
      <div class="section-heading"><h2>Close at hand <span class="heading-count">${records.length}</span></h2><a class="text-link" href="${path('share')}&mode=bulk">${icon('share')}Share IDs</a></div>
      ${records.length ? `<div class="identity-grid">${records.map(r => `<a class="id-tile pressable ${r.key === 'passport' ? 'passport' : ''}" href="${path('identity')}&template=${r.key}" aria-label="${r.title} demo, ${r.where}"><div class="tile-top"><span class="mini-document" aria-hidden="true"></span>${r.favorite ? icon('star','tile-star') : ''}</div><h3>${r.title}</h3><p class="tile-sub">${r.sub}</p>${status(r.kind,r.where)}</a>`).join('')}</div>` : '<div class="empty-result">No sample documents match.<br>Try “passport” or clear the filters.</div>'}
      <div class="section-heading"><h2>Next chapter</h2><a class="text-link" href="${path('trips')}">All trips ${icon('chevron')}</a></div>
      <a class="trip-mini pressable" href="${path('trip')}"><span class="destination-mark">${icon('folder')}</span><div><h3>Kyoto — Demo</h3><p>4 links on this device</p><span class="offline-small">${icon('download')}3 of 4 originals offline</span></div>${icon('chevron','chevron')}</a>
      <div class="reference-row"><span class="reference-icon">${icon('card')}</span><div><p>Everyday card — Demo</p><small>Reference only · ending DEMO</small></div><button class="text-link" data-action="card-reference">View</button></div>
    </div>`;
  }
  function identity() {
    const t = templates[state.template];
    const fields = [{key:'number',label:t.numberLabel,value:t.number},{key:'holder',label:'Name on document',value:'SAMPLE HOLDER'},{key:'expiry',label:'Expiry',value:'DEMO — no real date'}];
    return `<div class="page compact-top"><div class="back-row"><a class="back-link" href="${path('wallet')}">${icon('back')}Wallet</a><button class="icon-button" data-action="source-options" aria-label="Document options">${icon('more')}</button></div>
      <div class="detail-title"><p class="eyebrow">IDENTITY · SAVED COPY</p><div class="heading-row"><h1 class="page-heading">${t.title}</h1><span class="pill">${icon(t.storage === 'This device only' ? 'device' : 'both')}${t.storage === 'This device only' ? 'This device' : 'Device & Drive'}</span></div><p class="subtitle">A familiar copy. Kept close, kept private.</p></div>
      <div class="template-picker" aria-label="Identity template samples">${Object.entries(templates).map(([id,item]) => `<button data-action="template" data-template="${id}" class="${id === state.template ? 'active' : ''}" aria-pressed="${id === state.template}">${item.title}</button>`).join('')}</div>
      <div class="source-tabs" aria-label="Source pages">${t.side.map((side,i) => `<button class="source-tab ${state.side === i ? 'active' : ''}" data-action="side" data-side="${i}" aria-pressed="${state.side === i}">${side}</button>`).join('')}<span class="source-label">${state.side + 1} / 2</span></div>
      ${sourceArt({revealed:activeLease('source')})}
      <div class="reveal-control"><button class="text-link" data-action="reveal-source">${icon(activeLease('source') ? 'eyeOff' : 'eye')}${activeLease('source') ? 'Conceal source' : 'Reveal original'}</button><span class="lease-note">${icon('clock')}<span data-countdown>${activeLease('source') ? `${Math.ceil((state.leases.get('source')-performance.now())/1000)}s remaining` : 'Auto-hide in 30s'}</span></span></div>
      <div class="section-heading"><h2>Useful details</h2><a class="text-link" href="${path('review')}">Edit fields</a></div>
      <div class="field-list">${fields.map(f => `<div class="field-row"><div class="field-main"><span class="field-label">${f.label}</span><span class="field-value ${activeLease(f.key) ? '' : 'concealed'}">${activeLease(f.key) ? esc(f.value) : '<span aria-hidden="true">•••• ••••</span><span class="visually-hidden">Concealed</span>'}</span>${f.key === 'number' ? `<span class="field-provenance">${icon('check')}User entered · sample</span>` : ''}</div><div class="field-actions"><button class="icon-button" data-action="reveal-field" data-field="${f.key}" aria-label="${activeLease(f.key) ? 'Conceal' : 'Reveal'} ${f.label}">${icon(activeLease(f.key) ? 'eyeOff' : 'eye')}</button><button class="icon-button" data-action="copy" data-field="${f.key}" aria-label="Simulate copying ${f.label}">${icon('copy')}</button></div></div>`).join('')}</div>
      <div class="action-row"><a class="button primary" href="${path('share')}&template=${state.template}">${icon('share')}Share a copy</a><button class="button" data-action="save">${icon('download')}Save to Files</button></div>
      <p class="muted-note">${t.storage}. Revealing a source does not copy or share it.</p>
    </div>`;
  }
  function scenery(variant = 'kyoto') {
    return variant === 'kyoto' ? `<svg class="cover-illustration" viewBox="0 0 180 130" aria-hidden="true"><circle cx="125" cy="29" r="24" fill="currentColor" opacity=".13" stroke="none"/><path d="m8 118 55-43 38 43m-47-33 25-18 46 51m-55-26h88M105 118V52m29 66V52M90 49q30 9 59 0M91 56q30 9 58 0M100 42h40m-20-12v12M11 120h155"/><path d="m149 118 5-36m-4 15-12-7m15 0 12-12"/></svg>` : `<svg class="cover-illustration" viewBox="0 0 180 130" aria-hidden="true"><circle cx="117" cy="35" r="24" fill="currentColor" opacity=".13" stroke="none"/><path d="M0 112q30-19 60 0t60 0 60 0M0 122q30-19 60 0t60 0 60 0M51 102l4-72m-1 1q-25 4-30 20m30-20q23 4 28 20m-28-20q-11-20-29-13m29 13q13-20 31-13m-31 13v-16"/></svg>`;
  }
  function trips() {
    return `<div class="page"><div class="heading-row"><div><p class="eyebrow">ROOM FOR THE JOURNEY</p><h1 class="page-heading">Your trips.</h1></div><button class="icon-button filled" data-action="new-trip" aria-label="Create a sample trip">${icon('plus')}</button></div><p class="subtitle trips-subtitle">Tickets, stays, and the details between.</p>
      <a class="trip-card pressable" href="${path('trip')}"><div class="trip-cover"><span class="cover-label">A CHANGE OF SCENERY</span><span class="pill neutral">Demo itinerary</span><span class="cover-initial">Kyoto</span>${scenery()}</div><div class="trip-card-body"><h2>Kyoto — Demo</h2><p>A fictional autumn getaway</p><div class="trip-card-footer"><div class="avatars"><span class="doc-counter">${icon('plane')}</span><span class="doc-counter">${icon('file')}</span><span class="doc-counter">${icon('bed')}</span><span>4 links on this device</span></div><span class="pill">${icon('download')}3 / 4 offline</span></div></div></a>
      <button class="trip-card pressable secondary-trip" data-action="coast-trip"><span class="trip-cover ochre"><span class="cover-label">A LITTLE SUNSHINE</span><span class="pill neutral">Demo itinerary</span><span class="cover-initial">Coast</span>${scenery('coast')}</span><span class="trip-card-body"><strong class="trip-card-title">Coastal weekend — Demo</strong><span class="trip-card-description">Another place for a future plan</span><span class="trip-card-footer"><span class="avatars"><span class="doc-counter">${icon('bed')}</span><span>1 sample booking</span></span><span class="pill">${icon('download')}1 / 1 offline</span></span></span></button>
      <div class="info-note">${icon('link')}<span>A document can belong to more than one trip. Its storage choice stays its own.</span></div>
    </div>`;
  }
  function trip() {
    const rows = [
      {key:'ticket',title:'Flight ticket — Demo',sub:'Sample flight · PDF',icon:'plane',color:'blue',state:'Device & Drive · offline'},
      {key:'visa',title:'Visa copy — Demo',sub:'Saved copy · PDF',icon:'file',color:'green',state:'Device & Drive · offline'},
      {key:'booking',title:'Stay booking — Demo',sub:'Sample accommodation · PDF',icon:'bed',color:'',state:state.offlineAll ? 'Device & Drive · offline preview' : 'Cloud original · not offline',pending:!state.offlineAll},
      {title:'Passport — Demo',sub:'Reused from Wallet · no duplicate',icon:'id',color:'green',state:'This device only · offline',local:true}
    ];
    return `<div class="page compact-top"><div class="back-row"><a class="back-link" href="${path('trips')}">${icon('back')}Trips</a><button class="icon-button" data-action="trip-options" aria-label="Trip options">${icon('more')}</button></div><p class="eyebrow">YOUR JOURNEY, TOGETHER</p><h1 class="page-heading small">Kyoto — Demo</h1><div class="trip-subline">${icon('calendar')}Fictional itinerary <span aria-hidden="true">·</span> 4 links here</div>
      <div class="offline-panel"><div class="offline-top"><span class="offline-icon">${icon('download')}</span><div><h2>${state.offlineAll ? '4 of 4 originals available' : '3 of 4 originals offline'}</h2><p>${state.offlineAll ? 'Simulated state · no download occurred' : 'On this device · one booking still in Drive'}</p></div></div><div class="progress-track" aria-hidden="true">${[0,1,2,3].map((n) => `<span class="${n<3 || state.offlineAll ? 'done' : ''}"></span>`).join('')}</div><button class="text-link" data-action="offline">${state.offlineAll ? 'Reset the sample offline state' : 'Make trip available offline'} ${icon(state.offlineAll ? 'check' : 'down')}</button></div>
      <div class="section-heading"><h2>For the journey</h2><button class="text-link" data-action="add-link">${icon('plus')}Add a link</button></div>
      <div>${rows.map(r => `<a class="document-row pressable" href="${path(r.local ? 'identity' : 'share')}${r.local ? '&template=passport' : `&item=${r.key}`}"><span class="doc-thumb ${r.color}">${icon(r.icon)}</span><div class="doc-row-copy"><h3>${r.title}</h3><p>${r.sub}</p><span class="row-state ${r.pending ? 'pending' : ''}">${icon(r.local ? 'device' : r.pending ? 'cloud' : 'both')}${r.state}</span></div>${icon('chevron')}</a>`).join('')}</div>
      <div class="info-note green">${icon('device')}<span><strong>Your passport stays here.</strong><br>Its link is only on this device. The trip’s three other item links can sync; adding the passport did not upload it.</span></div>
      <p class="muted-note">Removing a link keeps the original in Wallet. A cloud original can still have its details stored on this device.</p>
    </div>`;
  }
  function review() {
    return `<div class="page compact-top"><div class="back-row"><a class="back-link" href="${path('wallet')}">${icon('back')}Wallet</a><span class="pill neutral">Sample draft</span></div><p class="eyebrow">ADD A DOCUMENT</p><h1 class="page-heading small">Make it yours.</h1><p class="subtitle">Keep the source. Add only the details you need.</p>
      <div class="source-card"><span class="doc-thumb green">${icon('file')}</span><div><h2>Passport copy — Demo</h2><p>Fictional source · 2 sample pages</p></div><span class="pill">Selected</span></div>
      <div class="step-label"><span class="step-number">1</span>Choose a template</div><button class="select-like" data-action="review-template">Passport ${icon('down')}</button>
      <div class="step-label"><span class="step-number">2</span>Your useful details</div><div class="info-note peach review-info">${icon('review')}<span>${state.reviewManual ? '<strong>Manual entry selected.</strong> Add only the optional fields you need. No extraction runs.' : 'These are <strong>mock extraction suggestions</strong>. Check the source and correct anything. Manual entry always works.'}</span></div>
      ${state.reviewSaved ? '<div class="review-banner" role="status"><strong>Reviewed in this preview.</strong>No document or field was saved outside this screen.</div>' : ''}
      <div class="review-field"><label for="review-number">Document number <span class="origin">${state.reviewManual ? 'Manual entry' : 'Mock suggestion'}</span></label><input id="review-number" autocomplete="off" spellcheck="false" maxlength="80" value="${esc(state.reviewNumber)}" aria-describedby="number-help"><small id="number-help">${state.reviewManual ? 'Optional · enter intentionally invalid demo text only.' : 'Deliberately invalid demo. Try correcting OOO1 to 0001.'}</small></div>
      <div class="review-field"><label for="review-holder">Name on document <span class="origin">Editable</span></label><input id="review-holder" autocomplete="off" spellcheck="false" maxlength="80" value="${esc(state.reviewHolder)}"></div>
      <label class="check-row"><input id="review-ack" type="checkbox" ${state.reviewAck ? 'checked' : ''}><span>I checked these sample fields or left them empty. This confirms my entry, not the identity document.</span></label>
      <button class="button primary full" data-action="review-save">${icon('check')}Save reviewed fields</button><button class="button quiet full" data-action="manual">Skip suggestions · enter manually</button><p class="muted-note">Optional fields can stay empty. Changing a field does not change the source image.</p>
    </div>`;
  }
  function share() {
    const original = state.shareMode === 'original';
    const backScreen=bulk ? 'wallet' : travelItem ? 'trip' : 'identity';
    return `<div class="page compact-top"><div class="back-row"><a class="back-link" href="${path(backScreen)}${backScreen === 'identity' ? `&template=${state.template}` : ''}">${icon('back')}${bulk ? 'Wallet' : travelItem ? 'Kyoto — Demo' : templates[state.template].title}</a><span class="pill neutral">Share preview</span></div><p class="eyebrow">YOU CHOOSE WHAT LEAVES</p><h1 class="page-heading small">${bulk ? 'Share your IDs.' : 'Share a copy.'}</h1><p class="subtitle">${bulk ? 'A deliberate selection, never your whole wallet.' : travelItem ? travelItem.title : `${templates[state.template].title} · keep the original in your wallet.`}</p>
      ${bulk ? `<div class="bulk-selection"><span class="bulk-selection-title">4 sample IDs selected</span><span>Passport · Aadhaar · Tax PAN · Driving licence</span><button class="text-link" data-action="bulk-selection">Review selection ${icon('chevron')}</button></div>` : ''}
      <fieldset class="share-options"><legend>Which copy?</legend><label class="selection-card ${!original ? 'selected' : ''}"><input type="radio" name="copy-kind" value="masked" ${!original ? 'checked' : ''}><span><strong>Masked copy</strong><small>Demo illustration with covered personal areas.</small></span></label><label class="selection-card ${original ? 'selected' : ''}"><input type="radio" name="copy-kind" value="original" ${original ? 'checked' : ''}><span><strong>Original</strong><small>All source details, codes and metadata.</small></span></label></fieldset>
      ${sourceArt({revealed:original,masked:!original,share:true})}<div class="share-preview-label"><span>${original ? 'Original illustration' : 'Mock mask illustration'}</span><span>${bulk ? 'ID 1 of 4 · page 1 selected' : travelItem ? 'Page 1 of 1 selected' : 'Page 1 of 2 selected'}</span></div>
      <button class="text-link" data-action="mask-details">${icon(original ? 'info' : 'eye')} ${original ? 'Review full-copy warning' : 'Review covered areas'}</button>
      <div class="share-warning"><strong>This leaves your wallet unencrypted.</strong><br>${original ? 'The original contains every detail. Recipient copies cannot be recalled.' : 'Masked output can lose text and accessibility. Covered travel codes may become unusable.'}</div>
      ${state.sharePrepared ? `<div class="inline-status" role="status">${icon('check')}Preview ready · preparation simulated</div><div class="action-row"><button class="button primary" data-action="mock-share">${icon('share')}Share</button><button class="button" data-action="email">${icon('file')}Email</button><button class="button" data-action="mock-save" aria-label="Simulate Save to Files">${icon('download')}Save</button></div>` : `<button class="button primary full" data-action="prepare">${icon('share')}Prepare ${original ? 'original' : 'masked'} ${bulk ? 'copies' : 'copy'}</button>`}
      <p class="muted-note">Design illustration only. No redacted file is generated or verified, and no files leave this preview.</p>
    </div>`;
  }
  function settings() {
    return `<div class="page"><div class="heading-row"><div><p class="eyebrow">A PLACE OF YOUR OWN</p><h1 class="page-heading">Settings.</h1></div><span class="icon-button" aria-hidden="true">${icon('settings')}</span></div>
      <div class="info-note green settings-local-note">${icon('device')}<span><strong>Local works without login.</strong><br>Your existing local documents stay available offline.</span></div>
      <a class="profile-entry" href="${path('profile')}"><span class="profile-avatar">AE</span><span><strong>Alex Example</strong><small>Private wallet profile</small></span>${icon('chevron')}</a>
      <section class="settings-section"><h2>Your account</h2><div class="settings-card"><p>${state.account ? `${state.account} selected · sign-in simulated. Drive remains a separate choice.` : 'Optional sign-in for account and cloud features. Choose Google or Apple.'}</p><div class="provider-buttons"><button class="provider-button" data-action="login" data-provider="Google"><span class="provider-letter" aria-hidden="true">G</span>Continue with Google</button><button class="provider-button apple" data-action="login" data-provider="Apple"><span class="provider-letter" aria-hidden="true">A</span>Continue with Apple</button></div></div></section>
      <section class="settings-section"><h2>Optional cloud storage</h2><div class="settings-card"><div class="card-heading"><h3>${icon('cloud')}Google Drive</h3><span class="pill ${state.drive ? '' : 'neutral'}">${state.drive ? 'Simulated' : 'Not connected'}</span></div><p>${state.drive ? 'Connection preview only. Device-only items and links remain on this device.' : 'A separate permission, even after Google or Apple sign-in. Choose which items may sync.'}</p><button class="button small" data-action="drive">${state.drive ? 'Review connection preview' : 'Connect Drive'}</button></div></section>
      <section class="settings-section"><h2>Privacy & recovery</h2><div class="settings-card rows"><div class="setting-row"><span class="setting-label">${icon('eyeOff')}Reveal auto-hide</span><span class="setting-value">30 seconds</span></div><div class="setting-row"><span class="setting-label">${icon('lock')}Conceal on background</span><span class="setting-value">Always on</span></div><button class="setting-row full-row-button" data-action="recovery"><span class="setting-label">${icon('key')}Recovery & backups</span>${icon('chevron')}</button><button class="setting-row full-row-button" data-action="legend"><span class="setting-label">${icon('both')}Storage labels</span>${icon('chevron')}</button></div></section>
      <p class="scope-note">Payment cards are references only: bank, nickname, last four and optional expiry. Full payment numbers and card images are not supported.</p>
    </div>`;
  }
  function profile() {
    return `<div class="page compact-top"><div class="back-row"><a class="back-link" href="${path('settings')}">${icon('back')}Settings</a><span class="pill neutral">Private profile</span></div><p class="eyebrow">THE PERSON BEHIND THE WALLET</p><h1 class="page-heading small">Your profile.</h1><p class="subtitle">A few details, just for your wallet.</p><div class="profile-hero"><span class="profile-avatar large">AE</span><h2>${state.profileName}</h2><p>Fictional profile · kept separate from sign-in</p></div><div class="field-list"><div class="field-row"><div class="field-main"><span class="field-label">Display name</span><span class="field-value">${state.profileName}</span></div><button class="text-link" data-action="profile-edit">Edit</button></div><div class="field-row"><div class="field-main"><span class="field-label">Profile email</span><span class="field-value ${activeLease('profileEmail') ? '' : 'concealed'}">${activeLease('profileEmail') ? 'demo@sample.invalid' : '<span aria-hidden="true">•••• ••••</span><span class="visually-hidden">Concealed</span>'}</span></div><div class="field-actions"><button class="icon-button" data-action="reveal-field" data-field="profileEmail" aria-label="${activeLease('profileEmail') ? 'Conceal' : 'Reveal'} profile email">${icon(activeLease('profileEmail') ? 'eyeOff' : 'eye')}</button><button class="icon-button" data-action="copy" data-field="profileEmail" aria-label="Simulate copying profile email">${icon('copy')}</button></div></div></div><div class="info-note green">${icon('portrait')}<span><strong>Your profile, your choice.</strong><br>Google or Apple sign-in does not overwrite it. Profile changes never silently change the fields on your IDs.</span></div><div class="settings-section"><h2>Keep the details distinct</h2><div class="settings-card"><p>Your wallet profile, your account provider, and your source documents each have their own purpose.</p><a class="text-link" href="${path('settings')}">Account & storage settings ${icon('chevron')}</a></div></div><p class="muted-note">Design preview only. No profile is encrypted or stored here.</p></div>`;
  }
  const renderers = {wallet,identity,trips,trip,review,share,settings,profile};
  function render(preserve = false) {
    const scroll = preserve ? view.scrollTop : 0;
    const focused = document.activeElement;
    const focusData = focused?.dataset ? {...focused.dataset} : null;
    view.innerHTML = renderers[screen]();
    view.scrollTop = scroll;
    if (preserve) matchingControl(focusData)?.focus({preventScroll:true});
  }
  if (templates[params.get('template')]) state.template = params.get('template');
  document.title = `${descriptions[screen].title} · DocWallet design preview`;
  document.getElementById('desktop-nav').innerHTML = screens.map((s,i) => `<a class="rail-link ${screen === s ? 'active' : ''}" href="${path(s)}" ${screen === s ? 'aria-current="page"' : ''}>${icon({identity:'id',trip:'folder',review:'review',profile:'portrait'}[s] || s)}<span>${{wallet:'Wallet',identity:'Identity detail',trips:'Trips',trip:'Trip detail',review:'Add & review',share:'Share a copy',settings:'Settings',profile:'Private profile'}[s]}</span><span class="rail-index">0${i+1}</span></a>`).join('');
  const tab = ['trips','trip'].includes(screen) ? 'trips' : ['settings','profile'].includes(screen) ? 'settings' : 'wallet';
  document.getElementById('mobile-nav').innerHTML = ['wallet','trips','settings'].map(s => `<a class="nav-item ${tab === s ? 'active' : ''}" href="${path(s)}" ${tab === s ? 'aria-current="page"' : ''}><span class="nav-icon">${icon(s)}</span><span>${s[0].toUpperCase()+s.slice(1)}</span></a>`).join('');
  document.getElementById('study-number').textContent = `0${screens.indexOf(screen)+1} / 08`;
  document.getElementById('study-title').textContent = descriptions[screen].title;
  document.getElementById('study-description').textContent = descriptions[screen].description;
  document.getElementById('study-hints').innerHTML = descriptions[screen].hints.map(t => `<li>${esc(t)}</li>`).join('');
  render();
  document.addEventListener('click', event => {
    const button = event.target.closest('[data-action]');
    if (!button) return;
    const action = button.dataset.action;
    if (action === 'filter') {state.filter = button.dataset.filter; render(true);}
    else if (action === 'template') {hideSensitive(false);state.template = button.dataset.template;state.side = 0;render(true);}
    else if (action === 'side') {hideSensitive(false);state.side = Number(button.dataset.side);render(true);}
    else if (action === 'reveal-source' || action === 'reveal-field') {
      const key = action === 'reveal-source' ? 'source' : button.dataset.field;
      if (activeLease(key)) {state.leases.delete(key);render(true);return;}
      ask('Confirm it’s you.',`Reveal ${key === 'source' ? 'this source illustration' : 'this sample field'} for up to 30 seconds while this preview stays in the foreground.`,() => {grantLease(key);notify('Reveal simulated · sample re-hides in 30 seconds.');},'In the product, this step uses a local presence or unlock check. It is simulated here.');
    }
    else if (action === 'copy') ask('Copy just this detail.', 'Confirm the requested field without revealing the rest of the source.',() => notify('Copy simulated · clipboard unchanged.'),'This design preview never reads or writes your clipboard.');
    else if (action === 'save') ask('Save the original?', 'The full source includes every detail and code. Saving creates an external, unencrypted copy.',() => notify('Save simulated · no file created.'),'No actual source or destination exists in this preview.','download','Simulate save');
    else if (action === 'source-options') ask('Your saved copy.', 'The original and useful details stay separate. Changing fields does not alter the source.',() => notify('Options preview closed.'),templates[state.template].storage === 'This device only' ? 'This device only means automatic Drive replication is not enabled for this sample.' : 'Device & Drive means this sample original is available locally and has a cloud copy.','info','Done');
    else if (action === 'offline') {state.offlineAll=!state.offlineAll;render(true);notify('Offline state simulated · no download occurred.');}
    else if (action === 'add-link') ask('Add a document link.', 'Choose an existing Wallet item. Its storage choice stays its own.',() => notify('Link selection simulated · passport storage unchanged.'),'A device-only item stays in the local trip overlay. No document is uploaded by adding a link.','link','Simulate link selection');
    else if (action === 'trip-options') ask('A place for the journey.', 'Removing a trip link keeps the document in Wallet and in any other trips.',() => notify('Trip options preview closed.'),'Trip details and item storage choices are separate.','folder','Done');
    else if (action === 'new-trip') ask('Room for another trip.', 'A trip collects links to your documents without duplicating the originals.',() => notify('New-trip action simulated · nothing saved.'),'This sample does not create or store a trip.','folder','Simulate new trip');
    else if (action === 'coast-trip') ask('Coastal weekend — Demo', 'This second trip is a visual sample. Kyoto contains the interactive trip detail.',() => notify('Coastal sample closed · no navigation changed.'),'One fictional booking is marked available offline.','folder','Done');
    else if (action === 'review-template') ask('Choose an identity template.', 'Passport, Aadhaar, tax PAN and driving licence provide different optional field labels.',() => notify('Passport retained for this sample.'),'Templates describe saved copies, not verified government credentials.','id','Keep Passport');
    else if (action === 'review-save') {
      if (!document.getElementById('review-ack').checked) {notify('Check the sample source and acknowledge the fields first.');document.getElementById('review-ack').focus();return;}
      const entered = document.getElementById('review-number').value.trim();
      state.reviewNumber=entered;state.reviewHolder=document.getElementById('review-holder').value;state.reviewAck=true;state.reviewSaved=true;render(true);notify('Review simulated · no fields or documents stored.');
    }
    else if (action === 'manual') {
      state.reviewSaved=false;state.reviewManual=true;state.reviewNumber='';state.reviewHolder='';state.reviewAck=false;render(true);
      document.getElementById('review-number').focus();notify('Manual sample entry selected · no OCR runs.');
    }
    else if (action === 'mask-details') ask(state.shareMode === 'original' ? 'The full source leaves.' : 'Review every covered area.', state.shareMode === 'original' ? 'Original sharing includes all printed and hidden source information.' : 'This drawing represents covered name, number, portrait and code areas. It is not a verified redacted output.',() => notify('Illustration review complete · no file inspected.'), state.shareMode === 'original' ? 'Recipient copies cannot be recalled.' : 'The original remains separate. Real masking needs source-bound geometry and output inspection.','eye','Return to preview');
    else if (action === 'prepare') {state.sharePrepared=true;render(true);notify('Preparation simulated · no file generated.');}
    else if (action === 'mock-share') notify('Share simulated · no share sheet opened or files sent.');
    else if (action === 'mock-save') notify('Save simulated · no file created.');
    else if (action === 'bulk-selection') ask('Four IDs, deliberately chosen.', 'Passport, Aadhaar, tax PAN and driving licence are selected in this sample. No payment card is included.',() => notify('Sample selection retained · no files selected.'),'Page 1 of each fictional source is represented. Every page and side would need explicit review before a real handoff.','id','Keep sample selection');
    else if (action === 'email') ask('Review the email handoff.', 'The product would pass the chosen copies to the device’s mail composer for your final review. It would not email documents from our server.',() => notify('Email handoff simulated · no composer opened or email sent.'),`To: design-recipient@sample.invalid<br>Attachments: ${bulk ? '4 one-page sample copies — one per ID' : '1 one-page sample copy'} · ${state.shareMode === 'original' ? 'original' : 'masked'} illustrations<br>Product preflight: at most 10 attachments, 6 MiB total. Actual byte sizes are not represented here.<br>Email copies leave your wallet unencrypted. Review the recipient in the mail app.<br>No real files or addresses are used.`,'share','Simulate composer handoff');
    else if (action === 'login') {const provider=button.dataset.provider;ask(`Continue with ${provider}?`,'Sign-in manages account features. It does not unlock a wallet or connect Drive.',() => {state.account=provider;render(true);notify(`${provider} sign-in simulated · no account connected.`);},'Local use without login remains available.','key','Simulate sign-in');}
    else if (action === 'drive') ask('Connect optional Drive.', 'Drive access is a separate choice after either Google or Apple sign-in. Choose which items may sync.',() => {state.drive=true;render(true);notify('Drive connection simulated · no consent or upload occurred.');},'Device-only documents and local trip links stay on this device.','cloud','Simulate Drive consent');
    else if (action === 'recovery') ask('Your way back in.', 'A recovery kit and a complete encrypted backup help restore a wallet on a replacement device.',() => notify('Recovery preview closed · no kit or backup created.'),'No secret, key, recovery file or backup is generated in this sample.','key','Done');
    else if (action === 'legend') ask('Know where the original is.', 'This device: original available here. Device & Drive: local original plus cloud copy. Cloud original: download needed to open offline.',() => notify('Storage legend closed.'),'Details and safe thumbnails may remain local even when the original is only in Drive.','both','Got it');
    else if (action === 'card-reference') ask('Everyday card — Demo', 'A reference for your card, not a stored payment card.',() => notify('Card reference preview closed.'),'Bank: Demo Bank<br>Nickname: Everyday — Demo<br>Last four: DEMO<br>Expiry: not entered<br><br>No full payment number or card image.','card','Done');
    else if (action === 'profile-edit') ask('Edit your private profile.', 'This changes only the fictional display name in this preview. It does not change sign-in details or any identity-document field.',() => {state.profileName=state.profileName==='Alex Example'?'A. Example':'Alex Example';render(true);notify('Profile edit simulated · no profile saved.');},'The concealed profile email stays unchanged. Only fixed fictional values are used.','portrait','Try a shorter display name');
  });
  document.addEventListener('input', event => {
    if (event.target.id === 'review-number' || event.target.id === 'review-holder') {
      if (event.target.id === 'review-number') state.reviewNumber=event.target.value;
      else state.reviewHolder=event.target.value;
      state.reviewSaved=false;state.reviewAck=false;document.getElementById('review-ack').checked=false;view.querySelector('.review-banner')?.remove();return;
    }
    if (event.target.id !== 'wallet-search') return;
    const input=event.target;const start=input.selectionStart;state.search=input.value;render(true);const next=document.getElementById('wallet-search');next.focus({preventScroll:true});
    try {next.setSelectionRange(start,start);} catch (_) { /* search input selection is browser-dependent */ }
  });
  document.addEventListener('change', event => {
    if (event.target.id === 'review-ack') {state.reviewAck=event.target.checked;return;}
    if (event.target.name !== 'copy-kind') return;
    if (event.target.value === 'masked') {state.shareMode='masked';state.sharePrepared=false;render(true);return;}
    ask('Share the original?', 'This choice includes all details, codes and metadata in the source. The copy will leave the wallet unencrypted.',() => {state.shareMode='original';state.sharePrepared=false;state.leases.set('share-original',performance.now()+30000);render(true);notify('Original selection simulated · no data shared.');},'A local presence check would be required. This screen only simulates it.','fingerprint','Choose original in preview');
  });
  setInterval(() => {
    const now=performance.now();let expired=false;
    for (const [key,deadline] of state.leases) if (deadline<=now) {state.leases.delete(key);expired=true;}
    if (expired && ['identity','profile'].includes(screen)) render(true);
    if (expired && screen === 'share' && state.shareMode==='original' && !activeLease('share-original')) {state.shareMode='masked';state.sharePrepared=false;render(true);}
    const countdown=document.querySelector('[data-countdown]');
    if (countdown && activeLease('source')) countdown.textContent=`${Math.ceil((state.leases.get('source')-now)/1000)}s remaining`;
  },500);
  function onBackground() {
    hideSensitive();
    if (dialog.open) {onConfirm=null;dialog.close('cancel');}
    toast.classList.remove('show');
    if (screen === 'share' && state.shareMode === 'original') {state.shareMode='masked';state.sharePrepared=false;render(true);}
  }
  document.addEventListener('visibilitychange',() => {if(document.hidden)onBackground();});
  window.addEventListener('pagehide',onBackground);
  window.addEventListener('blur',onBackground);
})();
