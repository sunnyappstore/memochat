const TOKEN_KEY = 'memokernel_jwt_token';
const THEME_KEY = 'memokernel_theme';

let mediaRecorder = null;
let recordedChunks = [];
let recTimerInterval = null;
let recSeconds = 0;

const state = {
  token: localStorage.getItem(TOKEN_KEY) || '',
  user: null,
  provider: 'gemini',
  conversations: [],
  activeConversationId: null,
  messages: [],
  memories: [],
  entities: [],
  auditLogs: [],
  reminders: [],
  files: [],
  channels: [],
  subscription: null,
  transactions: [],
  quizzes: [],
  activeQuiz: null,
  pendingAttachment: null,
  authMode: 'login',
  sending: false,
};

const $ = (id) => document.getElementById(id);

function showToast(msg) {
  const el = $('toast');
  el.textContent = msg;
  el.classList.remove('hidden');
  clearTimeout(showToast._timer);
  showToast._timer = setTimeout(() => el.classList.add('hidden'), 3200);
}

async function apiFetch(url, options = {}) {
  const headers = {
    'Content-Type': 'application/json',
    ...(options.headers || {}),
  };
  if (state.token) {
    headers.Authorization = `Bearer ${state.token}`;
  }
  const res = await fetch(url, { ...options, headers });
  if (res.status === 401 && state.token) {
    signOut();
    throw new Error('Session expired. Please sign in again.');
  }
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error(data.error || `Request failed (${res.status})`);
  }
  return data;
}

function signOut() {
  state.token = '';
  state.user = null;
  state.conversations = [];
  state.activeConversationId = null;
  state.messages = [];
  localStorage.removeItem(TOKEN_KEY);
  $('appShell').classList.add('hidden');
  $('authGate').classList.remove('hidden');
}

function setAuthMode(mode) {
  state.authMode = mode;
  $('tabLogin').classList.toggle('active', mode === 'login');
  $('tabRegister').classList.toggle('active', mode === 'register');
  $('nameFieldGroup').classList.toggle('hidden', mode === 'login');
  $('authName').required = mode === 'register';
  $('authSubmitBtn').textContent = mode === 'login' ? 'Sign In' : 'Create Account';
  const forgotLink = $('forgotPasswordLink');
  if (forgotLink) forgotLink.classList.toggle('hidden', mode === 'register');
  $('authError').classList.add('hidden');
  const okEl = $('authSuccess');
  if (okEl) okEl.classList.add('hidden');
  closeForgotPassword();
}

let forgotCodeSent = false;

function openForgotPassword() {
  forgotCodeSent = false;
  $('authForm').classList.add('hidden');
  const gSec = $('googleAuthSection');
  if (gSec) gSec.classList.add('hidden');
  document.querySelector('.auth-tabs')?.classList.add('hidden');
  $('forgotPasswordPanel').classList.remove('hidden');
  $('forgotEmail').value = $('authEmail').value.trim();
  $('forgotEmail').disabled = false;
  $('forgotCodeStep').classList.add('hidden');
  $('forgotCodeStep').style.display = 'none';
  $('forgotCode').value = '';
  $('forgotNewPassword').value = '';
  $('forgotConfirmPassword').value = '';
  $('forgotInfo').classList.add('hidden');
  $('forgotError').classList.add('hidden');
  $('forgotSubtitle').textContent = 'Enter your email address and we will send a 6-digit verification code.';
  $('forgotActionBtn').textContent = 'Send Reset Code';
  $('forgotActionBtn').disabled = false;
}

function closeForgotPassword() {
  const panel = $('forgotPasswordPanel');
  if (!panel || panel.classList.contains('hidden')) return;
  panel.classList.add('hidden');
  $('authForm').classList.remove('hidden');
  document.querySelector('.auth-tabs')?.classList.remove('hidden');
  if (state.googleClientId) {
    $('googleAuthSection')?.classList.remove('hidden');
  }
}

async function handleForgotAction() {
  const infoEl = $('forgotInfo');
  const errEl = $('forgotError');
  const btn = $('forgotActionBtn');
  infoEl.classList.add('hidden');
  errEl.classList.add('hidden');

  const email = $('forgotEmail').value.trim();
  if (!email || !email.includes('@')) {
    errEl.textContent = 'Please enter a valid email address.';
    errEl.classList.remove('hidden');
    return;
  }

  btn.disabled = true;
  try {
    if (!forgotCodeSent) {
      btn.textContent = 'Sending...';
      const data = await apiFetch('/api/auth/forgot-password', {
        method: 'POST',
        body: JSON.stringify({ email }),
      });
      forgotCodeSent = true;
      $('forgotEmail').disabled = true;
      $('forgotCodeStep').classList.remove('hidden');
      $('forgotCodeStep').style.display = 'flex';
      $('forgotSubtitle').textContent = 'Enter the 6-digit code sent to your email and choose a new password.';
      infoEl.textContent = data.message || 'If an account exists for this email, a 6-digit reset code has been sent.';
      infoEl.classList.remove('hidden');
      btn.textContent = 'Update Password';
    } else {
      const code = $('forgotCode').value.trim();
      const newPassword = $('forgotNewPassword').value;
      const confirmPassword = $('forgotConfirmPassword').value;
      if (!/^\d{6}$/.test(code)) {
        throw new Error('Please enter the 6-digit verification code.');
      }
      if (newPassword.length < 8) {
        throw new Error('Password must be at least 8 characters.');
      }
      if (newPassword !== confirmPassword) {
        throw new Error('Passwords do not match.');
      }
      btn.textContent = 'Updating...';
      await apiFetch('/api/auth/reset-password', {
        method: 'POST',
        body: JSON.stringify({ email, code, newPassword }),
      });
      $('authEmail').value = email;
      $('authPassword').value = '';
      closeForgotPassword();
      const okEl = $('authSuccess');
      if (okEl) {
        okEl.textContent = 'Password updated successfully! You can now sign in.';
        okEl.classList.remove('hidden');
      }
    }
  } catch (err) {
    errEl.textContent = err.message || 'Request failed. Please try again.';
    errEl.classList.remove('hidden');
    btn.textContent = forgotCodeSent ? 'Update Password' : 'Send Reset Code';
  } finally {
    btn.disabled = false;
  }
}

async function handleGoogleCredential(response) {
  const errEl = $('authError');
  errEl.classList.add('hidden');
  if (!response?.credential) return;
  try {
    const data = await apiFetch('/api/auth/google', {
      method: 'POST',
      body: JSON.stringify({
        idToken: response.credential,
        timezone: getBrowserTimezone(),
      }),
    });
    state.token = data.token;
    state.user = data.user;
    localStorage.setItem(TOKEN_KEY, data.token);
    await enterWorkspace();
  } catch (err) {
    errEl.textContent = err.message || 'Google sign-in failed. Please try again.';
    errEl.classList.remove('hidden');
  }
}

async function initGoogleSignIn() {
  try {
    const cfg = await apiFetch('/api/auth/config');
    if (!cfg?.googleClientId) return;
    state.googleClientId = cfg.googleClientId;

    const renderBtn = () => {
      if (!window.google?.accounts?.id) return false;
      window.google.accounts.id.initialize({
        client_id: cfg.googleClientId,
        callback: handleGoogleCredential,
      });
      const target = $('googleSignInBtn');
      if (target) {
        target.innerHTML = '';
        window.google.accounts.id.renderButton(target, {
          theme: document.documentElement.getAttribute('data-theme') === 'dark' ? 'filled_black' : 'outline',
          size: 'large',
          shape: 'rectangular',
          text: 'continue_with',
          width: Math.min(340, target.parentElement?.clientWidth || 320),
        });
      }
      if ($('forgotPasswordPanel')?.classList.contains('hidden')) {
        $('googleAuthSection')?.classList.remove('hidden');
      }
      return true;
    };

    if (!renderBtn()) {
      let attempts = 0;
      const timer = setInterval(() => {
        attempts++;
        if (renderBtn() || attempts > 30) clearInterval(timer);
      }, 250);
    }
  } catch {
    // Google Sign-In stays hidden if server config is unavailable
  }
}

function getBrowserTimezone() {
  try {
    return Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC';
  } catch {
    return 'UTC';
  }
}

async function handleAuthSubmit(e) {
  e.preventDefault();
  const errEl = $('authError');
  errEl.classList.add('hidden');

  const email = $('authEmail').value.trim();
  const password = $('authPassword').value;
  const name = $('authName').value.trim();

  try {
    const timezone = getBrowserTimezone();
    const endpoint = state.authMode === 'register' ? '/api/auth/register' : '/api/auth/login';
    const payload =
      state.authMode === 'register'
        ? { email, password, name, timezone }
        : { email, password, timezone };
    const data = await apiFetch(endpoint, { method: 'POST', body: JSON.stringify(payload) });

    state.token = data.token;
    state.user = data.user;
    localStorage.setItem(TOKEN_KEY, data.token);
    await enterWorkspace();
  } catch (err) {
    errEl.textContent = err.message;
    errEl.classList.remove('hidden');
  }
}

async function enterWorkspace() {
  $('authGate').classList.add('hidden');
  $('appShell').classList.remove('hidden');

  $('userName').textContent = state.user.name;
  $('userEmail').textContent = state.user.email;
  $('userAvatar').textContent = (state.user.name || 'U').slice(0, 1).toUpperCase();

  const browserTz = getBrowserTimezone();
  if (browserTz && state.user.timezone !== browserTz) {
    apiFetch('/api/auth/me/timezone', {
      method: 'PATCH',
      body: JSON.stringify({ timezone: browserTz }),
    })
      .then(() => {
        state.user.timezone = browserTz;
      })
      .catch(() => undefined);
  }

  await Promise.all([
    loadHealth(),
    loadConversations(),
    loadMemories(),
    loadReminders(),
    loadFiles(),
    loadFinance(),
    loadQuizzes(),
    loadHub(),
  ]);
}

async function loadHealth() {
  try {
    const h = await fetch('/api/health').then((r) => r.json());
    $('statStorage').textContent = h.storageMode === 'postgres-pgvector' ? 'Neon pgvector' : h.storageMode;
    $('statCache').textContent = `${h.cache.backend} (${Math.round(h.cache.hitRate * 100)}%)`;
    $('statWorker').textContent = `${h.worker.mode} (${h.worker.pending})`;
    $('cacheBadge').textContent = h.cache.backend === 'redis' ? 'Redis Cache' : 'LRU Cache';
    $('modelBadge').textContent =
      state.provider === 'gemini'
        ? h.llm.geminiConfigured
          ? h.llm.geminiChatModel
          : 'Gemini (Key Needed)'
        : h.llm.selfHostedModel;
  } catch {
    // ignore transient poll errors
  }
}

async function loadConversations() {
  const data = await apiFetch(`/api/users/${state.user.id}/conversations`);
  state.conversations = data.conversations || [];
  renderConversations();
  if (!state.activeConversationId && state.conversations.length > 0) {
    await selectConversation(state.conversations[0].id);
  }
}

function renderConversations() {
  const list = $('conversationList');
  if (state.conversations.length === 0) {
    list.innerHTML = `<div class="empty-list">No conversations yet. Click "+ New Chat" to begin.</div>`;
    return;
  }
  list.innerHTML = '';
  for (const c of state.conversations) {
    const btn = document.createElement('button');
    btn.className = `conv-item ${c.id === state.activeConversationId ? 'active' : ''}`;
    btn.type = 'button';
    btn.innerHTML = `
      <div class="conv-title">${escapeHtml(c.title)}</div>
      <div class="conv-date">${new Date(c.updatedAt).toLocaleString()}</div>
    `;
    btn.addEventListener('click', () => selectConversation(c.id));
    list.appendChild(btn);
  }
}

async function selectConversation(conversationId) {
  state.activeConversationId = conversationId;
  renderConversations();
  closeAllDrawers();
  const data = await apiFetch(`/api/users/${state.user.id}/conversations/${conversationId}/messages`);
  $('activeConvTitle').textContent = data.conversation.title;
  state.messages = data.messages || [];
  renderMessages();
}

async function createNewConversation() {
  const data = await apiFetch(`/api/users/${state.user.id}/conversations`, {
    method: 'POST',
    body: JSON.stringify({ title: 'New Conversation' }),
  });
  state.activeConversationId = data.conversation.id;
  state.messages = [];
  $('activeConvTitle').textContent = data.conversation.title;
  await loadConversations();
  renderMessages();
}

function renderMessages() {
  const container = $('messagesContainer');
  if (state.messages.length === 0) {
    container.innerHTML = `
      <div class="empty-chat">
        <img src="/logo.jpeg" alt="MemoKernel" class="empty-logo" />
        <h3>Welcome to Your AI Second Brain</h3>
        <p>Chat naturally in any language — or tap a quick starter below to try persistent memories, reminders, expenses, or voice notes.</p>
        <div class="quick-prompts">
          <button type="button" class="prompt-chip" data-prompt="Remind me about my product launch call tomorrow at 9 AM">⏰ Remind me: Launch call tomorrow at 9 AM</button>
          <button type="button" class="prompt-chip" data-prompt="Spent $24 on lunch today and lent Alex $60 for dinner">💰 Log $24 lunch &amp; $60 lent to Alex</button>
          <button type="button" class="prompt-chip" data-prompt="Remember I live in Berlin, I am vegetarian, and I prefer concise bullet points">🧠 Save my location, diet &amp; style</button>
          <button type="button" class="prompt-chip" data-prompt="What do you remember about me so far?">✨ What do you remember about me?</button>
        </div>
      </div>
    `;
    bindQuickPromptChips();
    return;
  }
  container.innerHTML = '';
  for (const m of state.messages) {
    const row = document.createElement('div');
    row.className = `msg-row ${m.role}${m.isError ? ' error' : ''}`;
    const metaParts = [];
    if (m.provider) metaParts.push(`<span>${escapeHtml(m.provider)}</span>`);
    if (m.latencyMs) metaParts.push(`<span>${m.latencyMs}ms</span>`);
    if (m.retrievedMemoryIds && m.retrievedMemoryIds.length > 0) {
      metaParts.push(`<span>${m.retrievedMemoryIds.length} memories injected</span>`);
    }
    const bubbleHtml =
      m.role === 'assistant' && !m.isError
        ? formatMarkdown(m.content)
        : m.role === 'user'
          ? formatUserMessage(m.content)
          : escapeHtml(m.content);
    row.innerHTML = `
      <div class="msg-bubble">${bubbleHtml}</div>
      ${metaParts.length ? `<div class="msg-meta">${metaParts.join('')}</div>` : ''}
    `;
    container.appendChild(row);
  }
  container.scrollTop = container.scrollHeight;
}

async function handleChatSubmit(e) {
  e.preventDefault();
  if (state.sending) return;
  const input = $('chatInput');
  const message = input.value.trim();
  const attachment = state.pendingAttachment;
  if (!message && !attachment) return;

  input.value = '';
  state.pendingAttachment = null;
  renderPendingAttachment();
  state.sending = true;
  $('sendBtn').disabled = true;

  const displayMsg = attachment ? `${message ? message + '\n' : ''}[Attached: ${attachment.filename}]` : message;
  state.messages.push({ role: 'user', content: displayMsg });
  const assistantDraft = { role: 'assistant', content: 'Thinking...', retrievedMemoryIds: [] };
  state.messages.push(assistantDraft);
  renderMessages();

  try {
    const res = await fetch('/api/chat', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${state.token}`,
      },
      body: JSON.stringify({
        conversationId: state.activeConversationId || undefined,
        message,
        attachments: attachment ? [attachment] : [],
        provider: state.provider,
        stream: true,
        timezone: getBrowserTimezone(),
      }),
    });

    if (!res.ok) {
      const errJson = await res.json().catch(() => ({}));
      throw new Error(errJson.error || `Chat failed (${res.status})`);
    }

    const reader = res.body.getReader();
    const decoder = new TextDecoder();
    let buffer = '';
    assistantDraft.content = '';

    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      buffer += decoder.decode(value, { stream: true });
      const blocks = buffer.split('\n\n');
      buffer = blocks.pop() || '';

      for (const block of blocks) {
        const lines = block.split('\n');
        let eventName = 'message';
        let dataStr = '';
        for (const line of lines) {
          if (line.startsWith('event:')) eventName = line.slice(6).trim();
          if (line.startsWith('data:')) dataStr += line.slice(5).trim();
        }
        if (!dataStr) continue;
        const payload = JSON.parse(dataStr);

        if (eventName === 'meta') {
          state.activeConversationId = payload.conversationId;
          assistantDraft.retrievedMemoryIds = (payload.retrievedMemories || []).map((r) => r.memory.id);
          $('chatStatusLine').textContent = `Injected ${payload.retrievedMemories?.length || 0} memories & ${
            payload.retrievedEntities?.length || 0
          } graph entities (${payload.cacheHit ? 'Cache HIT' : 'DB Sync'})`;
        } else if (eventName === 'token') {
          assistantDraft.content += payload.token || '';
          renderMessages();
        } else if (eventName === 'done') {
          assistantDraft.provider = payload.providerUsed;
          assistantDraft.latencyMs = payload.latencyMs;
          renderMessages();
          await loadConversations();
          setTimeout(() => {
            loadMemories();
            loadReminders();
            loadFiles();
            loadFinance();
            loadHealth();
          }, 1200);
        } else if (eventName === 'error') {
          assistantDraft.content = `Error (${payload.code || 'LLM'}): ${payload.message}`;
          assistantDraft.isError = true;
          renderMessages();
        }
      }
    }
  } catch (err) {
    assistantDraft.content = err.message;
    assistantDraft.isError = true;
    renderMessages();
  } finally {
    state.sending = false;
    $('sendBtn').disabled = false;
  }
}

async function loadMemories() {
  if (!state.user) return;
  const includeInactive = $('includeInactiveToggle').checked;
  const data = await apiFetch(
    `/api/users/${state.user.id}/memories?includeInactive=${includeInactive}`
  );
  state.memories = data.memories || [];
  state.entities = data.entities || [];
  state.auditLogs = data.auditLogs || [];

  $('memCount').textContent = String(state.memories.length);
  $('entityCount').textContent = String(state.entities.length);

  renderMemories();
  renderEntities();
  renderAudit();
}

function renderMemories() {
  const list = $('memoriesList');
  if (state.memories.length === 0) {
    list.innerHTML = `<div class="empty-list">No persistent memories stored yet.</div>`;
    return;
  }
  list.innerHTML = '';
  for (const m of state.memories) {
    const card = document.createElement('div');
    card.className = `mem-card ${m.status !== 'active' ? 'inactive' : ''}`;
    card.innerHTML = `
      <div class="mem-card-top">
        <div class="tag-row">
          <span class="tag tag-green">${escapeHtml(m.category)}</span>
          <span class="tag tag-gold">${escapeHtml(m.memoryType || 'semantic')}</span>
          ${m.status !== 'active' ? `<span class="tag tag-muted">${escapeHtml(m.status)}</span>` : ''}
        </div>
        <span style="font-size:0.72rem;color:var(--ink-muted)">imp ${Number(m.importance).toFixed(2)}</span>
      </div>
      <div class="mem-content">${escapeHtml(m.content)}</div>
      <div class="mem-footer">
        <span>Accessed ${m.accessCount || 0}x</span>
        <div class="mem-actions">
          ${
            m.status === 'active'
              ? `<button class="icon-action" data-edit="${m.id}">Edit</button>
                 <button class="icon-action delete" data-del="${m.id}">Delete</button>`
              : ''
          }
        </div>
      </div>
    `;
    const editBtn = card.querySelector('[data-edit]');
    const delBtn = card.querySelector('[data-del]');
    if (editBtn) {
      editBtn.addEventListener('click', async () => {
        const updated = prompt('Edit memory content:', m.content);
        if (!updated || updated.trim() === m.content) return;
        await apiFetch(`/api/users/${state.user.id}/memories/${m.id}`, {
          method: 'PATCH',
          body: JSON.stringify({ content: updated.trim() }),
        });
        showToast('Memory updated & re-embedded');
        await loadMemories();
      });
    }
    if (delBtn) {
      delBtn.addEventListener('click', async () => {
        await apiFetch(`/api/users/${state.user.id}/memories/${m.id}`, { method: 'DELETE' });
        showToast('Memory removed');
        await loadMemories();
      });
    }
    list.appendChild(card);
  }
}

function renderEntities() {
  const list = $('entitiesList');
  if (state.entities.length === 0) {
    list.innerHTML = `<div class="empty-list">No knowledge graph triplets extracted yet.</div>`;
    return;
  }
  list.innerHTML = '';
  for (const e of state.entities) {
    const card = document.createElement('div');
    card.className = 'mem-card';
    card.innerHTML = `
      <div class="entity-triplet">(${escapeHtml(e.subject)}) --[${escapeHtml(e.predicate)}]--> (${escapeHtml(e.object)})</div>
      <div class="mem-footer">
        <span>Confidence ${(Number(e.confidence) * 100).toFixed(0)}%</span>
        <button class="icon-action delete" type="button">Expire</button>
      </div>
    `;
    card.querySelector('button').addEventListener('click', async () => {
      await apiFetch(`/api/users/${state.user.id}/entities/${e.id}`, { method: 'DELETE' });
      showToast('Entity triplet expired');
      await loadMemories();
    });
    list.appendChild(card);
  }
}

function renderAudit() {
  const list = $('auditList');
  if (state.auditLogs.length === 0) {
    list.innerHTML = `<div class="empty-list">No audit events recorded yet.</div>`;
    return;
  }
  list.innerHTML = '';
  for (const log of state.auditLogs) {
    const card = document.createElement('div');
    card.className = 'mem-card';
    card.innerHTML = `
      <div class="mem-card-top">
        <span class="tag tag-gold">${escapeHtml(log.action)}</span>
        <span style="font-size:0.7rem;color:var(--ink-muted)">${new Date(log.createdAt).toLocaleTimeString()}</span>
      </div>
      <div class="mem-content" style="font-size:0.78rem;font-family:'JetBrains Mono',monospace;">
        ${escapeHtml(JSON.stringify(log.details))}
      </div>
    `;
    list.appendChild(card);
  }
}

function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function renderVaultFileEmbed(fileId) {
  const file = (state.files || []).find((f) => f.id === fileId);
  if (!file || !file.downloadUrl) {
    return `<div class="chat-vault-missing">📎 Saved Vault File (open Vault tab to view)</div>`;
  }
  const safeUrl = escapeHtml(file.downloadUrl);
  const safeName = escapeHtml(file.filename || 'Saved file');
  if (file.kind === 'image') {
    return `<div class="chat-vault-embed"><a class="chat-vault-img-link" href="${safeUrl}" target="_blank" rel="noreferrer" title="Open full image"><img src="${safeUrl}" alt="${safeName}" class="chat-vault-img" loading="lazy" /></a><div class="chat-vault-caption"><span class="chat-vault-name">🖼️ ${safeName}</span><a class="chat-vault-btn" href="${safeUrl}" target="_blank" rel="noreferrer">Open ↗</a></div></div>`;
  }
  if (file.kind === 'audio') {
    return `<div class="chat-vault-embed"><audio controls src="${safeUrl}" class="chat-vault-audio"></audio><div class="chat-vault-caption"><span class="chat-vault-name">🎵 ${safeName}</span><a class="chat-vault-btn" href="${safeUrl}" target="_blank" rel="noreferrer">Download ↗</a></div></div>`;
  }
  return `<a class="chat-vault-file" href="${safeUrl}" target="_blank" rel="noreferrer"><span class="chat-vault-name">📄 ${safeName}</span><span class="chat-vault-btn">Open ↗</span></a>`;
}

function formatUserMessage(str) {
  const raw = String(str ?? '');
  const markerRegex = /\[(Image\/Photo|PDF Document|Voice Note Transcript)(?::\s*([^\]]+))?\]\n?/g;
  if (!markerRegex.test(raw)) {
    return escapeHtml(raw);
  }
  markerRegex.lastIndex = 0;
  const matches = [];
  let match;
  while ((match = markerRegex.exec(raw)) !== null) {
    matches.push({
      index: match.index,
      end: match.index + match[0].length,
      kind: match[1],
      name: (match[2] || '').trim(),
    });
  }

  const caption = raw.slice(0, matches[0].index).trim();
  const parts = [];
  if (caption) {
    parts.push(`<div class="user-msg-caption">${escapeHtml(caption)}</div>`);
  }

  for (let i = 0; i < matches.length; i++) {
    const cur = matches[i];
    const nextStart = i + 1 < matches.length ? matches[i + 1].index : raw.length;
    const body = raw.slice(cur.end, nextStart).trim();
    const isVoice = cur.kind === 'Voice Note Transcript';
    const isPdf = cur.kind === 'PDF Document';
    const icon = isVoice ? '🎤' : isPdf ? '📄' : '🖼️';
    const title = cur.name || (isVoice ? 'Voice Note' : isPdf ? 'PDF Document' : 'Attached Photo');
    const toggleLabel = isVoice ? 'Transcript' : 'AI Summary';
    const formattedBody = formatMarkdown(body).replace(/^\s*\*\s+/gm, '• ');

    parts.push(
      `<details class="user-att-card"><summary class="user-att-summary"><span class="user-att-left"><span class="user-att-icon">${icon}</span><span class="user-att-title">${escapeHtml(title)}</span></span><span class="user-att-toggle">${toggleLabel} ▾</span></summary>${formattedBody ? `<div class="user-att-body">${formattedBody}</div>` : ''}</details>`
    );
  }

  return parts.join('');
}

function formatMarkdown(str) {
  const normalized = String(str ?? '')
    .replace(/\n*\s*(\[\[\s*[A-Za-z_]*VAULT_FILE\s*:\s*[a-zA-Z0-9_-]+\s*\]\])\s*\n*/gi, '\n$1\n')
    .trim();
  return escapeHtml(normalized)
    .replace(/\n?\[\[\s*[A-Za-z_]*VAULT_FILE\s*:\s*([a-zA-Z0-9_-]+)\s*\]\]\n?/gi, (_m, id) =>
      renderVaultFileEmbed(id)
    )
    .replace(/`([^`]+)`/g, '<code>$1</code>')
    .replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
    .replace(/(^|\s)\*([^*]+)\*(?=\s|[.,!?:;]|$)/g, '$1<em>$2</em>');
}

// Event Wiring
$('tabLogin').addEventListener('click', () => setAuthMode('login'));
$('tabRegister').addEventListener('click', () => setAuthMode('register'));
$('authForm').addEventListener('submit', handleAuthSubmit);
$('forgotPasswordLink')?.addEventListener('click', openForgotPassword);
$('backToLoginBtn')?.addEventListener('click', closeForgotPassword);
$('forgotActionBtn')?.addEventListener('click', handleForgotAction);
$('logoutBtn').addEventListener('click', signOut);
$('newChatBtn').addEventListener('click', createNewConversation);
$('chatForm').addEventListener('submit', handleChatSubmit);
$('includeInactiveToggle').addEventListener('change', loadMemories);

$('chatInput').addEventListener('keydown', (e) => {
  if (e.key === 'Enter' && !e.shiftKey) {
    e.preventDefault();
    $('chatForm').requestSubmit();
  }
});

$('chatInput').addEventListener('input', (e) => {
  const el = e.target;
  el.style.height = 'auto';
  el.style.height = `${Math.min(el.scrollHeight, 140)}px`;
});

document.querySelectorAll('.seg-btn').forEach((btn) => {
  btn.addEventListener('click', () => {
    state.provider = btn.dataset.provider;
    document.querySelectorAll('.seg-btn').forEach((b) => b.classList.toggle('active', b === btn));
    loadHealth();
  });
});

function renderPendingAttachment() {
  const bar = $('pendingAttachmentBar');
  if (!state.pendingAttachment) {
    bar.classList.add('hidden');
    bar.innerHTML = '';
    return;
  }
  bar.classList.remove('hidden');
  bar.innerHTML = `
    <span>📎 ${escapeHtml(state.pendingAttachment.filename)} (${escapeHtml(state.pendingAttachment.mimeType)})</span>
    <button type="button" class="icon-action delete" id="clearAttachBtn">Remove</button>
  `;
  $('clearAttachBtn').addEventListener('click', () => {
    state.pendingAttachment = null;
    renderPendingAttachment();
  });
}

function fileToBase64(file) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => {
      const result = String(reader.result || '');
      const base64 = result.includes(',') ? result.split(',')[1] : result;
      resolve(base64);
    };
    reader.onerror = () => reject(new Error('Failed to read file'));
    reader.readAsDataURL(file);
  });
}

async function loadReminders() {
  if (!state.user) return;
  try {
    const data = await apiFetch(`/api/users/${state.user.id}/reminders`);
    state.reminders = data.reminders || [];
    $('remCount').textContent = String(state.reminders.length);
    renderReminders();
  } catch {
    // ignore
  }
}

function renderReminders() {
  const list = $('remindersList');
  if (!list) return;
  if (state.reminders.length === 0) {
    list.innerHTML = `<div class="empty-list">No active reminders. Add one above or ask in chat (e.g. "Remind me about the client call tomorrow at 9 AM").</div>`;
    return;
  }
  list.innerHTML = '';
  for (const r of state.reminders) {
    const card = document.createElement('div');
    card.className = 'mem-card';
    card.innerHTML = `
      <div class="mem-card-top">
        <div class="tag-row">
          <span class="tag tag-green">${escapeHtml(r.status)}</span>
          ${r.recurrence !== 'none' ? `<span class="tag tag-gold">🔁 ${escapeHtml(r.recurrence)}</span>` : ''}
        </div>
        <span style="font-size:0.72rem;color:var(--ink-muted)">${new Date(r.dueAt).toLocaleString()}</span>
      </div>
      <div class="mem-content">${escapeHtml(r.title)}</div>
      <div class="mem-footer">
        <span>via ${escapeHtml(r.channel)}</span>
        <div class="mem-actions">
          <button class="icon-action" data-snooze="${r.id}" type="button">Snooze 1h</button>
          <button class="icon-action" data-done="${r.id}" type="button">Done</button>
          <button class="icon-action delete" data-cancel="${r.id}" type="button">Cancel</button>
        </div>
      </div>
    `;
    card.querySelector('[data-snooze]').addEventListener('click', async () => {
      await apiFetch(`/api/users/${state.user.id}/reminders/${r.id}/snooze`, {
        method: 'POST',
        body: JSON.stringify({ minutes: 60 }),
      });
      showToast('Reminder snoozed 1 hour');
      await loadReminders();
    });
    card.querySelector('[data-done]').addEventListener('click', async () => {
      await apiFetch(`/api/users/${state.user.id}/reminders/${r.id}/complete`, { method: 'POST' });
      showToast('Reminder completed');
      await loadReminders();
    });
    card.querySelector('[data-cancel]').addEventListener('click', async () => {
      await apiFetch(`/api/users/${state.user.id}/reminders/${r.id}`, { method: 'DELETE' });
      showToast('Reminder cancelled');
      await loadReminders();
    });
    list.appendChild(card);
  }
}

async function loadFiles() {
  if (!state.user) return;
  try {
    const data = await apiFetch(`/api/users/${state.user.id}/files`);
    state.files = data.files || [];
    $('fileCount').textContent = String(state.files.length);
    if ($('vaultBackendBadge') && data.vault) {
      $('vaultBackendBadge').textContent =
        data.vault.backend === 'cloudflare-r2' ? `Cloudflare R2 (${data.vault.bucket})` : 'Local Vault (R2 Ready)';
    }
    renderFiles();
  } catch {
    // ignore
  }
}

function renderFiles() {
  const list = $('filesList');
  if (!list) return;
  if (state.files.length === 0) {
    list.innerHTML = `<div class="empty-list">No files in Vault yet. Upload prescriptions, bills, PDFs, or voice notes.</div>`;
    return;
  }
  list.innerHTML = '';
  for (const f of state.files) {
    const card = document.createElement('div');
    card.className = 'mem-card';
    const sizeKb = Math.max(1, Math.round((f.sizeBytes || 0) / 1024));
    card.innerHTML = `
      <div class="mem-card-top">
        <div class="tag-row">
          <span class="tag tag-green">${escapeHtml(f.kind)}</span>
          <span class="tag tag-gold">${escapeHtml(f.storageBackend)}</span>
        </div>
        <span style="font-size:0.72rem;color:var(--ink-muted)">${sizeKb} KB</span>
      </div>
      <div class="mem-content"><strong>${escapeHtml(f.filename)}</strong>${f.extractedSummary ? `<div style="margin-top:4px;font-size:0.8rem;color:var(--ink-secondary)">${escapeHtml(f.extractedSummary.slice(0, 160))}</div>` : ''}</div>
      <div class="mem-footer">
        <span>${new Date(f.createdAt).toLocaleDateString()}</span>
        <div class="mem-actions">
          <button class="icon-action" data-download="${f.id}" type="button">Open</button>
          <button class="icon-action delete" data-delfile="${f.id}" type="button">Delete</button>
        </div>
      </div>
    `;
    card.querySelector('[data-download]').addEventListener('click', () => {
      if (f.downloadUrl && f.downloadUrl.startsWith('http')) {
        window.open(f.downloadUrl, '_blank', 'noreferrer');
      } else {
        fetch(f.downloadUrl, { headers: { Authorization: `Bearer ${state.token}` } })
          .then((r) => r.blob())
          .then((blob) => {
            const url = URL.createObjectURL(blob);
            window.open(url, '_blank');
          })
          .catch(() => showToast('Download failed'));
      }
    });
    card.querySelector('[data-delfile]').addEventListener('click', async () => {
      await apiFetch(`/api/users/${state.user.id}/files/${f.id}`, { method: 'DELETE' });
      showToast('File deleted from vault');
      await loadFiles();
    });
    list.appendChild(card);
  }
}

async function loadHub() {
  if (!state.user) return;
  try {
    const [chData, subData, calData] = await Promise.all([
      apiFetch(`/api/users/${state.user.id}/channels`),
      apiFetch(`/api/users/${state.user.id}/subscription`),
      apiFetch(`/api/users/${state.user.id}/calendar/status`),
    ]);
    state.channels = chData.channels || [];
    state.subscription = subData.subscription || null;
    if ($('mcpEndpointCode')) {
      $('mcpEndpointCode').textContent = `${window.location.origin}/api/mcp`;
    }
    if ($('currentPlanBadge') && state.subscription) {
      const planLabel = state.subscription.plan.replace(/_/g, ' ').toUpperCase();
      const isPro = state.subscription.plan !== 'free' && state.subscription.status === 'active';
      $('currentPlanBadge').textContent = planLabel;
      $('currentPlanBadge').className = `tag ${isPro ? 'tag-green' : 'tag-gold'}`;
      if ($('subscriptionStatusText')) {
        $('subscriptionStatusText').textContent = isPro
          ? 'Your Pro subscription is active across Web, Mobile App & Telegram (Unlimited AI chat, memories, reminders & Cloud Vault).'
          : 'Download the MemoKernel mobile app and sign in with this same email to upgrade — Pro syncs instantly across Web, Mobile & Telegram.';
      }
      if ($('storeUpgradeButtons')) {
        $('storeUpgradeButtons').classList.toggle('hidden', isPro);
      }
      const links = subData.storeLinks || {};
      if ($('googlePlayUpgradeLink') && links.googlePlayUrl) {
        $('googlePlayUpgradeLink').href = links.googlePlayUrl;
      }
      if ($('appStoreUpgradeLink')) {
        if (links.appStoreUrl) {
          $('appStoreUpgradeLink').href = links.appStoreUrl;
          $('appStoreUpgradeLink').classList.remove('hidden');
        } else {
          $('appStoreUpgradeLink').classList.add('hidden');
        }
      }
    }
    if ($('gcalStatusBadge') && calData) {
      $('gcalStatusBadge').textContent = calData.connected ? 'Connected' : 'Not Connected';
      $('gcalStatusBadge').className = `tag ${calData.connected ? 'tag-green' : 'tag-gold'}`;
      $('gcalStatusText').textContent = calData.connected
        ? `Synced with ${calData.googleEmail || 'Google Calendar'}${calData.lastSyncedAt ? ` (last: ${new Date(calData.lastSyncedAt).toLocaleTimeString()})` : ''}`
        : 'Sync MemoKernel reminders & Google Calendar events both ways automatically.';
      $('gcalConnectBtn').classList.toggle('hidden', Boolean(calData.connected));
      $('gcalSyncBtn').classList.toggle('hidden', !calData.connected);
      $('gcalDisconnectBtn').classList.toggle('hidden', !calData.connected);
    }
    renderChannels();
  } catch {
    // ignore
  }
}

function renderChannels() {
  const list = $('channelsList');
  if (!list) return;
  const badge = $('channelsStatusBadge');
  if (badge) {
    badge.textContent =
      state.channels.length > 0 ? `${state.channels.length} Connected` : 'Multi-Channel';
    badge.className = `tag ${state.channels.length > 0 ? 'tag-green' : 'tag-gold'}`;
  }
  if (state.channels.length === 0) {
    list.innerHTML = `<div class="channel-empty">No messaging accounts linked yet.</div>`;
    return;
  }
  list.innerHTML = state.channels
    .map((c) => {
      const isTg = c.platform === 'telegram';
      const label = isTg ? 'Telegram' : 'WhatsApp';
      const icon = isTg ? '✈️' : '💬';
      return `
        <div class="channel-item">
          <div class="channel-item-left">
            <span class="channel-item-icon ${isTg ? 'tg' : 'wa'}">${icon}</span>
            <div class="channel-item-meta">
              <div class="channel-item-name">${label}</div>
              <div class="channel-item-id">${escapeHtml(c.externalId)}</div>
            </div>
          </div>
          <span class="channel-synced-pill"><span class="sync-dot"></span>Synced</span>
        </div>`;
    })
    .join('');
}

async function loadFinance() {
  if (!state.user) return;
  try {
    const data = await apiFetch(`/api/users/${state.user.id}/finance`);
    state.transactions = data.transactions || [];
    const s = data.summary || {
      currency: 'USD',
      totalExpense: 0,
      totalIncome: 0,
      netBalance: 0,
      totalLent: 0,
      totalBorrowed: 0,
    };
    const sym = s.currency === 'EUR' ? '€' : s.currency === 'USD' ? '$' : `${s.currency} `;
    if ($('finNetBadge')) $('finNetBadge').textContent = `Net ${sym}${s.netBalance}`;
    if ($('finExpText')) $('finExpText').textContent = `Expense: ${sym}${s.totalExpense}`;
    if ($('finIncText')) $('finIncText').textContent = `Income: ${sym}${s.totalIncome}`;
    if ($('finLentText')) $('finLentText').textContent = `Lent: ${sym}${s.totalLent}`;
    if ($('finBorText')) $('finBorText').textContent = `Borrowed: ${sym}${s.totalBorrowed}`;
    renderFinance();
  } catch {
    // ignore
  }
}

function renderFinance() {
  const list = $('financeList');
  if (!list) return;
  if (state.transactions.length === 0) {
    list.innerHTML = `<div class="empty-list">No transactions yet. Log above or chat e.g. "Spent $24 on lunch today".</div>`;
    return;
  }
  list.innerHTML = '';
  for (const tx of state.transactions) {
    const card = document.createElement('div');
    card.className = 'mem-card';
    const sym = tx.currency === 'EUR' ? '€' : tx.currency === 'USD' ? '$' : `${tx.currency} `;
    card.innerHTML = `
      <div class="mem-card-top">
        <div class="tag-row">
          <span class="tag ${tx.type === 'income' ? 'tag-green' : 'tag-gold'}">${escapeHtml(tx.type)}</span>
          <span class="tag tag-muted">${escapeHtml(tx.category)}</span>
        </div>
        <strong>${sym}${Number(tx.amount).toLocaleString()}</strong>
      </div>
      <div class="mem-content">${escapeHtml(tx.note || tx.counterparty || 'Transaction')}${tx.counterparty ? ` <span style="color:var(--ink-muted)">(${escapeHtml(tx.counterparty)})</span>` : ''}</div>
      <div class="mem-footer">
        <span>${new Date(tx.occurredAt).toLocaleDateString()}</span>
        <button class="icon-action delete" type="button">Delete</button>
      </div>
    `;
    card.querySelector('button').addEventListener('click', async () => {
      await apiFetch(`/api/users/${state.user.id}/finance/${tx.id}`, { method: 'DELETE' });
      showToast('Transaction deleted');
      await loadFinance();
    });
    list.appendChild(card);
  }
}

async function loadQuizzes() {
  if (!state.user) return;
  try {
    const data = await apiFetch(`/api/users/${state.user.id}/quizzes`);
    state.quizzes = data.quizzes || [];
    renderQuizzes();
  } catch {
    // ignore
  }
}

function renderActiveQuiz(quiz, submission = null) {
  const box = $('activeQuizBox');
  if (!box) return;
  if (!quiz) {
    box.innerHTML = '';
    return;
  }
  box.innerHTML = `
    <div class="mem-card">
      <div class="mem-card-top">
        <strong>📝 ${escapeHtml(quiz.topic)}</strong>
        ${submission ? `<span class="tag tag-green">${submission.score}/${submission.totalQuestions} (${submission.percentage}%)</span>` : `<span class="tag tag-gold">${quiz.questions.length} Qs</span>`}
      </div>
      <form id="quizTakeForm" style="margin-top:8px;display:flex;flex-direction:column;gap:10px;">
        ${quiz.questions
          .map((q, qi) => {
            const br = submission?.breakdown?.[qi];
            return `
              <div style="border-top:1px solid var(--border-subtle);padding-top:8px;">
                <div style="font-size:0.84rem;font-weight:600;margin-bottom:4px;">${qi + 1}. ${escapeHtml(q.question)}</div>
                ${q.options
                  .map(
                    (opt, oi) => `
                  <label style="display:block;font-size:0.8rem;margin:3px 0;cursor:pointer;">
                    <input type="radio" name="q_${qi}" value="${oi}" ${br && br.selectedIndex === oi ? 'checked' : ''} />
                    ${escapeHtml(opt)}
                    ${br && oi === q.correctIndex ? ' ✅' : ''}
                  </label>`
                  )
                  .join('')}
                ${br ? `<div style="font-size:0.75rem;color:${br.isCorrect ? 'var(--green-primary)' : 'var(--danger)'};margin-top:4px;">${br.isCorrect ? 'Correct!' : 'Incorrect.'} ${escapeHtml(br.explanation)}</div>` : ''}
              </div>
            `;
          })
          .join('')}
        ${!submission ? `<button type="submit" class="btn-primary btn-xs">Submit Answers</button>` : ''}
      </form>
    </div>
  `;
  const form = $('quizTakeForm');
  if (form && !submission) {
    form.addEventListener('submit', async (e) => {
      e.preventDefault();
      const answers = quiz.questions.map((_, qi) => {
        const checked = form.querySelector(`input[name="q_${qi}"]:checked`);
        return checked ? Number(checked.value) : -1;
      });
      const res = await apiFetch(`/api/users/${state.user.id}/quizzes/${quiz.id}/submit`, {
        method: 'POST',
        body: JSON.stringify({ answers }),
      });
      showToast(`Quiz Score: ${res.score}/${res.totalQuestions} (${res.percentage}%)`);
      renderActiveQuiz(res.quiz, res);
      await loadQuizzes();
    });
  }
}

function renderQuizzes() {
  const list = $('quizzesList');
  if (!list) return;
  if (state.quizzes.length === 0) {
    list.innerHTML = `<div class="empty-list">No quizzes yet. Click "Generate Quiz" to practice from your saved notes!</div>`;
    return;
  }
  list.innerHTML = '';
  for (const q of state.quizzes) {
    const card = document.createElement('div');
    card.className = 'mem-card';
    card.innerHTML = `
      <div class="mem-card-top">
        <strong>${escapeHtml(q.topic)}</strong>
        <span class="tag ${q.score !== null ? 'tag-green' : 'tag-gold'}">${q.score !== null ? `${q.score}/${q.totalQuestions}` : `${q.totalQuestions} Qs`}</span>
      </div>
      <div class="mem-footer">
        <span>${new Date(q.createdAt).toLocaleDateString()}</span>
        <button class="icon-action" type="button">Take Quiz</button>
      </div>
    `;
    card.querySelector('button').addEventListener('click', () => renderActiveQuiz(q));
    list.appendChild(card);
  }
}

document.querySelectorAll('.insp-tab').forEach((tab) => {
  tab.addEventListener('click', () => {
    const target = tab.dataset.tab;
    document.querySelectorAll('.insp-tab').forEach((t) => t.classList.toggle('active', t === tab));
    $('tabPanelMemories').classList.toggle('hidden', target !== 'memories');
    $('tabPanelReminders').classList.toggle('hidden', target !== 'reminders');
    $('tabPanelVault').classList.toggle('hidden', target !== 'vault');
    $('tabPanelFinance').classList.toggle('hidden', target !== 'finance');
    $('tabPanelQuiz').classList.toggle('hidden', target !== 'quiz');
    $('tabPanelEntities').classList.toggle('hidden', target !== 'entities');
    $('tabPanelHub').classList.toggle('hidden', target !== 'hub');
    $('tabPanelAudit').classList.toggle('hidden', target !== 'audit');
  });
});

$('addFinanceForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const amount = Number($('finAmount').value);
  if (!amount || amount <= 0) return;
  await apiFetch(`/api/users/${state.user.id}/finance`, {
    method: 'POST',
    body: JSON.stringify({
      type: $('finType').value,
      amount,
      category: $('finCategory').value.trim() || 'other',
      note: $('finNote').value.trim(),
    }),
  });
  $('finAmount').value = '';
  $('finNote').value = '';
  showToast('Transaction logged');
  await loadFinance();
});

$('generateQuizForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const btn = $('generateQuizBtn');
  btn.disabled = true;
  try {
    showToast('Generating AI Study Quiz from your notes...');
    const res = await apiFetch(`/api/users/${state.user.id}/quizzes/generate`, {
      method: 'POST',
      body: JSON.stringify({
        topic: $('quizTopicInput').value.trim(),
        count: Number($('quizCountSelect').value) || 5,
        provider: state.provider,
      }),
    });
    renderActiveQuiz(res.quiz);
    await loadQuizzes();
    showToast('Quiz ready!');
  } catch (err) {
    showToast(err.message);
  } finally {
    btn.disabled = false;
  }
});

$('attachFileBtn').addEventListener('click', () => $('chatFileInput').click());
$('chatFileInput').addEventListener('change', async (e) => {
  const file = e.target.files?.[0];
  if (!file) return;
  try {
    const dataBase64 = await fileToBase64(file);
    state.pendingAttachment = {
      filename: file.name,
      mimeType: file.type || 'application/octet-stream',
      dataBase64,
    };
    renderPendingAttachment();
  } catch (err) {
    showToast(err.message);
  }
  e.target.value = '';
});

$('addReminderForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const title = $('remTitle').value.trim();
  const dueLocal = $('remDueAt').value;
  if (!title || !dueLocal) return;
  try {
    await apiFetch(`/api/users/${state.user.id}/reminders`, {
      method: 'POST',
      body: JSON.stringify({
        title,
        dueAt: new Date(dueLocal).toISOString(),
        timezone: getBrowserTimezone(),
        recurrence: $('remRecurrence').value,
      }),
    });
    $('remTitle').value = '';
    showToast('Proactive reminder scheduled');
    await loadReminders();
  } catch (err) {
    showToast(err.message);
  }
});

$('vaultUploadBtn').addEventListener('click', () => $('vaultFileInput').click());
$('vaultFileInput').addEventListener('change', async (e) => {
  const file = e.target.files?.[0];
  if (!file) return;
  try {
    showToast('Uploading to File Vault...');
    const dataBase64 = await fileToBase64(file);
    await apiFetch(`/api/users/${state.user.id}/files`, {
      method: 'POST',
      body: JSON.stringify({
        filename: file.name,
        mimeType: file.type || 'application/octet-stream',
        dataBase64,
        analyzeWithAI: true,
        saveAsMemory: true,
      }),
    });
    showToast(`Saved "${file.name}" to Vault`);
    await Promise.all([loadFiles(), loadMemories()]);
  } catch (err) {
    showToast(err.message);
  }
  e.target.value = '';
});

$('ingestUrlForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const url = $('ingestUrlInput').value.trim();
  const note = $('ingestUrlNote').value.trim();
  if (!url) return;
  try {
    showToast('Ingesting URL / YouTube...');
    await apiFetch(`/api/users/${state.user.id}/ingest/url`, {
      method: 'POST',
      body: JSON.stringify({ url, note, provider: state.provider }),
    });
    $('ingestUrlInput').value = '';
    $('ingestUrlNote').value = '';
    showToast('URL summarized & saved to Memory');
    await loadMemories();
  } catch (err) {
    showToast(err.message);
  }
});

let tgLinkPollTimer = null;

function stopTgLinkPoll() {
  if (tgLinkPollTimer) {
    clearInterval(tgLinkPollTimer);
    tgLinkPollTimer = null;
  }
}

document.querySelectorAll('.channel-plat-btn').forEach((btn) => {
  btn.addEventListener('click', () => {
    const plat = btn.dataset.platform || 'telegram';
    document.querySelectorAll('.channel-plat-btn').forEach((b) => {
      const active = b.dataset.platform === plat;
      b.classList.toggle('active', active);
      b.setAttribute('aria-selected', String(active));
    });
    const isTg = plat === 'telegram';
    $('tgQuickConnectBox')?.classList.toggle('hidden', !isTg);
    $('linkChannelForm')?.classList.toggle('hidden', isTg);
    if (!isTg) {
      $('channelPlatform').value = 'whatsapp';
      $('channelExternalId').focus();
    }
  });
});

$('tgOneClickBtn')?.addEventListener('click', async () => {
  const btn = $('tgOneClickBtn');
  const prevCount = state.channels.filter((c) => c.platform === 'telegram').length;
  btn.disabled = true;
  btn.textContent = 'Opening Telegram...';
  try {
    const res = await apiFetch(`/api/users/${state.user.id}/channels/telegram/connect-link`, {
      method: 'POST',
    });
    window.open(res.deepLink, '_blank', 'noopener,noreferrer');
    showToast('Tap START in Telegram to finish connecting!');
    stopTgLinkPoll();
    let ticks = 0;
    tgLinkPollTimer = setInterval(async () => {
      ticks++;
      if (ticks > 30) {
        stopTgLinkPoll();
        return;
      }
      await loadHub();
      const nowCount = state.channels.filter((c) => c.platform === 'telegram').length;
      if (nowCount > prevCount) {
        stopTgLinkPoll();
        showToast('Telegram connected & synced!');
        await Promise.all([loadConversations(), loadMemories(), loadReminders(), loadFinance()]);
      }
    }, 3000);
  } catch (err) {
    showToast(err.message);
  } finally {
    btn.disabled = false;
    btn.textContent = '✈️ Connect Telegram (1-Click)';
  }
});

async function submitManualChannelLink(platform, externalId, inputEl) {
  if (!externalId) return;
  try {
    const res = await apiFetch(`/api/users/${state.user.id}/channels/link`, {
      method: 'POST',
      body: JSON.stringify({ platform, externalId }),
    });
    if (inputEl) inputEl.value = '';
    showToast(
      res.mergedFromUserId
        ? `Linked ${platform} & merged previous history`
        : `Linked ${platform} account`
    );
    await Promise.all([
      loadHub(),
      ...(res.mergedFromUserId
        ? [loadConversations(), loadMemories(), loadReminders(), loadFinance()]
        : []),
    ]);
  } catch (err) {
    showToast(err.message);
  }
}

$('linkTelegramManualForm')?.addEventListener('submit', async (e) => {
  e.preventDefault();
  await submitManualChannelLink('telegram', $('tgManualExternalId').value.trim(), $('tgManualExternalId'));
});

$('linkChannelForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const platform = $('channelPlatform').value || 'whatsapp';
  await submitManualChannelLink(platform, $('channelExternalId').value.trim(), $('channelExternalId'));
});

$('copyMcpConfigBtn').addEventListener('click', async () => {
  const cfg = JSON.stringify(
    {
      mcpServers: {
        memokernel: {
          url: `${window.location.origin}/api/mcp`,
          headers: { Authorization: `Bearer ${state.token}` },
        },
      },
    },
    null,
    2
  );
  await navigator.clipboard.writeText(cfg).catch(() => undefined);
  showToast('MCP client config copied to clipboard');
});

$('gcalConnectBtn').addEventListener('click', async () => {
  try {
    const res = await apiFetch(`/api/users/${state.user.id}/calendar/auth-url`);
    if (res.authUrl) window.location.href = res.authUrl;
  } catch (err) {
    showToast(err.message);
  }
});

$('gcalSyncBtn').addEventListener('click', async () => {
  try {
    showToast('Syncing Google Calendar...');
    const res = await apiFetch(`/api/users/${state.user.id}/calendar/sync`, { method: 'POST' });
    const s = res.sync;
    showToast(`Synced: ${s.pushed} pushed, ${s.pulled} pulled, ${s.updated} updated`);
    await Promise.all([loadReminders(), loadHub()]);
  } catch (err) {
    showToast(err.message);
  }
});

$('gcalDisconnectBtn').addEventListener('click', async () => {
  await apiFetch(`/api/users/${state.user.id}/calendar`, { method: 'DELETE' });
  showToast('Google Calendar disconnected');
  await loadHub();
});

$('toggleAddMemBtn').addEventListener('click', () => {
  $('addMemoryForm').classList.toggle('hidden');
});

$('addMemoryForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const content = $('newMemContent').value.trim();
  if (!content) return;
  await apiFetch(`/api/users/${state.user.id}/memories`, {
    method: 'POST',
    body: JSON.stringify({
      content,
      category: $('newMemCategory').value,
      memoryType: $('newMemType').value,
    }),
  });
  $('newMemContent').value = '';
  $('addMemoryForm').classList.add('hidden');
  showToast('Persistent memory saved');
  await loadMemories();
});

$('compactBtn').addEventListener('click', async () => {
  try {
    const res = await apiFetch(`/api/users/${state.user.id}/memories/compact`, {
      method: 'POST',
      body: JSON.stringify({ provider: state.provider, force: true }),
    });
    const c = res.compaction;
    showToast(`Compacted ${c.episodicCompacted} episodic -> ${c.semanticCreated} semantic`);
    await loadMemories();
  } catch (err) {
    showToast(err.message);
  }
});

$('gdprPurgeBtn').addEventListener('click', async () => {
  if (!confirm('GDPR Article 17 Erasure: Permanently delete your account, conversations, memories, and knowledge graph?')) {
    return;
  }
  await apiFetch('/api/auth/me', { method: 'DELETE' });
  showToast('All user data permanently purged');
  signOut();
});

// Theme Toggle (Light / Dark)
function applyTheme(theme) {
  document.documentElement.dataset.theme = theme;
  localStorage.setItem(THEME_KEY, theme);
  document.querySelectorAll('.theme-toggle-btn').forEach((btn) => {
    btn.textContent = theme === 'dark' ? '☀️' : '🌙';
  });
}

applyTheme(localStorage.getItem(THEME_KEY) || 'light');

document.querySelectorAll('.theme-toggle-btn').forEach((btn) => {
  btn.addEventListener('click', () => {
    const next = document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark';
    applyTheme(next);
  });
});

// Mobile & Tablet Slide-Over Drawers
function closeAllDrawers() {
  $('leftSidebar')?.classList.remove('open');
  $('rightInspector')?.classList.remove('open');
  $('drawerBackdrop')?.classList.add('hidden');
}

$('openSidebarBtn')?.addEventListener('click', () => {
  $('rightInspector')?.classList.remove('open');
  $('leftSidebar')?.classList.add('open');
  $('drawerBackdrop')?.classList.remove('hidden');
});

$('closeSidebarBtn')?.addEventListener('click', closeAllDrawers);

$('openInspectorBtn')?.addEventListener('click', () => {
  $('leftSidebar')?.classList.remove('open');
  $('rightInspector')?.classList.add('open');
  $('drawerBackdrop')?.classList.remove('hidden');
});

$('closeInspectorBtn')?.addEventListener('click', closeAllDrawers);
$('drawerBackdrop')?.addEventListener('click', closeAllDrawers);

// Quick-Start Banglish & English Prompt Chips
function bindQuickPromptChips() {
  document.querySelectorAll('.prompt-chip').forEach((chip) => {
    chip.addEventListener('click', () => {
      const prompt = chip.dataset.prompt;
      if (!prompt) return;
      $('chatInput').value = prompt;
      $('chatForm').requestSubmit();
    });
  });
}
bindQuickPromptChips();

// Browser Voice Note Recorder (MediaRecorder API)
$('voiceRecordBtn')?.addEventListener('click', async () => {
  const btn = $('voiceRecordBtn');
  if (mediaRecorder && mediaRecorder.state === 'recording') {
    mediaRecorder.stop();
    return;
  }
  if (!navigator.mediaDevices?.getUserMedia) {
    showToast('Voice recording is not supported in this browser');
    return;
  }
  try {
    const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
    const mimeType = MediaRecorder.isTypeSupported('audio/webm;codecs=opus')
      ? 'audio/webm'
      : 'audio/ogg';
    recordedChunks = [];
    mediaRecorder = new MediaRecorder(stream, { mimeType });

    mediaRecorder.ondataavailable = (ev) => {
      if (ev.data.size > 0) recordedChunks.push(ev.data);
    };

    mediaRecorder.onstop = async () => {
      clearInterval(recTimerInterval);
      stream.getTracks().forEach((t) => t.stop());
      btn.classList.remove('recording');
      btn.textContent = '🎤';

      const blob = new Blob(recordedChunks, { type: mimeType });
      if (blob.size < 200) return;
      const ext = mimeType.includes('ogg') ? 'ogg' : 'webm';
      const file = new File([blob], `voice-note-${Date.now()}.${ext}`, { type: mimeType });
      const dataBase64 = await fileToBase64(file);
      state.pendingAttachment = {
        filename: file.name,
        mimeType,
        dataBase64,
      };
      renderPendingAttachment();
      showToast('Voice note attached — press Send to transcribe!');
    };

    mediaRecorder.start();
    recSeconds = 0;
    btn.classList.add('recording');
    btn.textContent = '⏹ 0:00';
    recTimerInterval = setInterval(() => {
      recSeconds++;
      const m = Math.floor(recSeconds / 60);
      const s = String(recSeconds % 60).padStart(2, '0');
      btn.textContent = `⏹ ${m}:${s}`;
    }, 1000);
  } catch (err) {
    showToast(err.message || 'Microphone access denied');
  }
});

// Boot
async function boot() {
  initGoogleSignIn();
  if (!state.token) {
    $('authGate').classList.remove('hidden');
    return;
  }
  try {
    const data = await apiFetch('/api/auth/me');
    state.user = data.user;
    await enterWorkspace();
  } catch {
    signOut();
  }
}

boot();
