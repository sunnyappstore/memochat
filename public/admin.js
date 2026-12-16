const TOKEN_KEY = 'memokernel_admin_token';
const THEME_KEY = 'memokernel_admin_theme';

const $ = (id) => document.getElementById(id);

const state = {
  token: localStorage.getItem(TOKEN_KEY) || '',
  user: null,
  filter: 'all',
  search: '',
  section: 'overview',
};

function showToast(msg, isError = false) {
  const el = $('adminToast');
  el.textContent = msg;
  el.style.background = isError ? '#dc2626' : '';
  el.style.color = isError ? '#ffffff' : '';
  el.classList.remove('hidden');
  clearTimeout(showToast._t);
  showToast._t = setTimeout(() => el.classList.add('hidden'), 3200);
}

function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function formatBytes(bytes) {
  if (!bytes || bytes < 1024) return `${bytes || 0} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  if (bytes < 1024 * 1024 * 1024) return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

async function api(path, opts = {}) {
  const headers = {
    'Content-Type': 'application/json',
    ...(state.token ? { Authorization: `Bearer ${state.token}` } : {}),
    ...(opts.headers || {}),
  };
  const res = await fetch(path, { ...opts, headers });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const err = new Error(data.error || `Request failed (${res.status})`);
    err.status = res.status;
    throw err;
  }
  return data;
}

function applyTheme(theme) {
  document.documentElement.setAttribute('data-theme', theme);
  localStorage.setItem(THEME_KEY, theme);
}

function showLogin(errorMsg = '') {
  $('adminShell').classList.add('hidden');
  $('adminLoginGate').classList.remove('hidden');
  const errEl = $('adminLoginError');
  if (errorMsg) {
    errEl.textContent = errorMsg;
    errEl.classList.remove('hidden');
  } else {
    errEl.classList.add('hidden');
  }
}

function showShell() {
  $('adminLoginGate').classList.add('hidden');
  $('adminShell').classList.remove('hidden');
  if (state.user) {
    $('adminNameLabel').textContent = state.user.name || 'Admin';
    $('adminEmailLabel').textContent = state.user.email || '';
  }
}

function switchSection(sec) {
  state.section = sec;
  document.querySelectorAll('.nav-btn').forEach((b) => {
    b.classList.toggle('active', b.dataset.section === sec);
  });
  $('secOverview').classList.toggle('hidden', sec !== 'overview');
  $('secUsers').classList.toggle('hidden', sec !== 'users');
  $('secBroadcast').classList.toggle('hidden', sec !== 'broadcast');

  const meta = {
    overview: ['Overview & System Health', 'Real-time metrics across Web, Mobile App & Telegram'],
    users: ['Users & Subscriptions', 'Search accounts, grant Pro plans, and manage access'],
    broadcast: ['Telegram Broadcast Center', 'Reach connected users directly on Telegram'],
  };
  $('sectionTitle').textContent = meta[sec][0];
  $('sectionSub').textContent = meta[sec][1];
}

async function loadOverview() {
  const data = await api('/api/admin/overview');
  const k = data.kpis;
  $('kpiTotalUsers').textContent = k.totalUsers;
  $('kpiNewToday').textContent = `+${k.newUsersToday} today`;
  $('kpiProUsers').textContent = k.proUsers;
  $('kpiProBreakdown').textContent = `${k.proMonthlyCount} monthly · ${k.proYearlyCount} yearly`;
  $('kpiMrr').textContent = `$${Number(k.estimatedMrrUsd || 0).toFixed(2)}`;
  $('kpiTodayMsgs').textContent = k.todayMessages;
  $('kpiFreeQuota').textContent = `Free limit: ${data.limits.maxDailyMessages}/day`;
  $('kpiMemRem').textContent = `${k.totalMemories} / ${k.activeReminders}`;
  $('kpiTgCount').textContent = `${k.telegramLinkedCount} Telegram linked`;
  $('kpiVault').textContent = formatBytes(k.totalVaultBytes);
  $('kpiVaultFiles').textContent = `${k.totalVaultFiles} files stored`;

  const h = data.systemHealth;
  $('uptimeBadge').textContent = `Uptime ${Math.floor(h.uptimeSeconds / 60)}m`;
  const healthItems = [
    ['Database', h.databaseMode, true],
    ['Redis Cache', h.redisBackend, h.redisBackend === 'redis'],
    ['Gemini AI', h.geminiConfigured ? 'Configured' : 'Missing', h.geminiConfigured],
    ['Telegram Bot', h.telegramConfigured ? 'Connected' : 'Off', h.telegramConfigured],
    ['RevenueCat', h.revenueCatConfigured ? 'Live Webhook' : 'Unset', h.revenueCatConfigured],
    ['Cloud Vault', h.vaultBackend, true],
  ];
  $('healthGrid').innerHTML = healthItems
    .map(
      ([label, val, ok]) => `
      <div class="health-item">
        <span>${escapeHtml(label)}</span>
        <strong style="color:${ok ? 'var(--emerald)' : 'var(--gold)'}">${escapeHtml(val)}</strong>
      </div>`
    )
    .join('');

  const heavy = data.topHeavyUsers || [];
  $('heavyUsersList').innerHTML = heavy.length
    ? heavy
        .map(
          (u) => `
      <div class="heavy-row">
        <div>
          <strong>${escapeHtml(u.name)}</strong>
          <small>${escapeHtml(u.email)} · ${escapeHtml(u.plan.toUpperCase())}</small>
        </div>
        <span class="pill ${u.todayMessages >= 15 ? 'pill-red' : 'pill-green'}">
          ${u.todayMessages} msgs today
        </span>
      </div>`
        )
        .join('')
    : '<p class="muted-text">No user activity yet today.</p>';
}

async function loadUsers() {
  const params = new URLSearchParams({ q: state.search, filter: state.filter });
  const data = await api(`/api/admin/users?${params.toString()}`);
  const tbody = $('usersTableBody');

  if (!data.users || data.users.length === 0) {
    tbody.innerHTML = '<tr><td colspan="6" style="text-align:center;color:var(--ink-muted);padding:24px;">No users match your filter.</td></tr>';
    return;
  }

  tbody.innerHTML = data.users
    .map((u) => {
      const isPro = u.plan !== 'free';
      const planBadge = `<span class="pill ${isPro ? 'pill-green' : 'pill-gold'}">${escapeHtml(
        u.plan.replace(/_/g, ' ').toUpperCase()
      )}</span>`;
      const msgQuota = u.dailyLimit > 0 ? `${u.todayMessages}/${u.dailyLimit}` : `${u.todayMessages} / ∞`;
      return `
        <tr>
          <td class="user-cell">
            <strong>${escapeHtml(u.name)} ${u.role === 'admin' ? '👑' : ''}</strong>
            <small>${escapeHtml(u.email)}</small>
          </td>
          <td>${planBadge}</td>
          <td>${escapeHtml(msgQuota)}</td>
          <td>${u.memoriesCount} mem · ${formatBytes(u.vaultBytes)}</td>
          <td>${u.telegramLinked ? '<span class="pill pill-green">Telegram</span>' : '<span class="pill pill-gold">App/Web</span>'}</td>
          <td>
            <div class="action-row">
              ${
                isPro
                  ? `<button class="btn-ghost btn-xs" data-plan-user="${escapeHtml(u.id)}" data-plan="free">Set Free</button>`
                  : `<button class="btn-primary btn-xs" data-plan-user="${escapeHtml(u.id)}" data-plan="pro_monthly">Grant Pro</button>`
              }
              <button class="btn-danger-ghost btn-xs" data-delete-user="${escapeHtml(u.id)}" data-email="${escapeHtml(u.email)}">Delete</button>
            </div>
          </td>
        </tr>`;
    })
    .join('');

  tbody.querySelectorAll('[data-plan-user]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const userId = btn.dataset.planUser;
      const plan = btn.dataset.plan;
      btn.disabled = true;
      try {
        await api(`/api/admin/users/${userId}/plan`, {
          method: 'PATCH',
          body: JSON.stringify({ plan }),
        });
        showToast(`Plan updated to ${plan.toUpperCase()}`);
        await refreshAll();
      } catch (err) {
        showToast(err.message, true);
        btn.disabled = false;
      }
    });
  });

  tbody.querySelectorAll('[data-delete-user]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const userId = btn.dataset.deleteUser;
      const email = btn.dataset.email;
      if (!confirm(`Permanently delete ${email} and ALL their memories, chats & vault files?`)) return;
      btn.disabled = true;
      try {
        await api(`/api/admin/users/${userId}`, { method: 'DELETE' });
        showToast(`Deleted ${email}`);
        await refreshAll();
      } catch (err) {
        showToast(err.message, true);
        btn.disabled = false;
      }
    });
  });
}

async function refreshAll() {
  try {
    await Promise.all([loadOverview(), loadUsers()]);
  } catch (err) {
    if (err.status === 401 || err.status === 403) {
      localStorage.removeItem(TOKEN_KEY);
      state.token = '';
      showLogin(err.message);
    } else {
      showToast(err.message, true);
    }
  }
}

async function bootstrap() {
  applyTheme(localStorage.getItem(THEME_KEY) || 'light');

  if (!state.token) {
    showLogin();
    return;
  }
  try {
    const me = await api('/api/auth/me');
    state.user = me.user;
    await loadOverview();
    showShell();
    await loadUsers();
  } catch (err) {
    localStorage.removeItem(TOKEN_KEY);
    state.token = '';
    showLogin(err.status === 403 ? 'Access Denied: Admin account required.' : '');
  }
}

// Event Listeners
$('adminLoginForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const btn = $('adminLoginBtn');
  btn.disabled = true;
  $('adminLoginError').classList.add('hidden');
  try {
    const res = await api('/api/auth/login', {
      method: 'POST',
      body: JSON.stringify({
        email: $('adminEmail').value.trim(),
        password: $('adminPassword').value,
      }),
    });
    state.token = res.token;
    state.user = res.user;
    localStorage.setItem(TOKEN_KEY, res.token);
    await loadOverview();
    showShell();
    await loadUsers();
  } catch (err) {
    localStorage.removeItem(TOKEN_KEY);
    state.token = '';
    showLogin(err.message || 'Login failed');
  } finally {
    btn.disabled = false;
  }
});

$('adminLogoutBtn').addEventListener('click', () => {
  localStorage.removeItem(TOKEN_KEY);
  state.token = '';
  state.user = null;
  showLogin();
});

$('themeToggleBtn').addEventListener('click', () => {
  const next = document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
  applyTheme(next);
});

$('refreshAllBtn').addEventListener('click', () => refreshAll());

$('triggerRemindersBtn').addEventListener('click', async () => {
  const btn = $('triggerRemindersBtn');
  btn.disabled = true;
  try {
    const res = await api('/api/admin/ops/trigger-reminders', { method: 'POST' });
    showToast(`Reminder cron ran: ${JSON.stringify(res.stats || {})}`);
  } catch (err) {
    showToast(err.message, true);
  } finally {
    btn.disabled = false;
  }
});

document.querySelectorAll('.nav-btn').forEach((btn) => {
  btn.addEventListener('click', () => switchSection(btn.dataset.section));
});

let searchTimer;
$('userSearchInput').addEventListener('input', (e) => {
  state.search = e.target.value.trim();
  clearTimeout(searchTimer);
  searchTimer = setTimeout(() => loadUsers(), 240);
});

document.querySelectorAll('.filter-pill').forEach((pill) => {
  pill.addEventListener('click', () => {
    state.filter = pill.dataset.filter;
    document.querySelectorAll('.filter-pill').forEach((p) => p.classList.toggle('active', p === pill));
    loadUsers();
  });
});

$('broadcastForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const target = $('broadcastTarget').value;
  const message = $('broadcastMessage').value.trim();
  if (message.length < 3) return;
  const btn = $('sendBroadcastBtn');
  btn.disabled = true;
  $('broadcastResult').textContent = 'Sending...';
  try {
    const res = await api('/api/admin/broadcast/telegram', {
      method: 'POST',
      body: JSON.stringify({ target, message }),
    });
    $('broadcastResult').textContent = `Delivered: ${res.sent}/${res.matched} (Failed: ${res.failed})`;
    $('broadcastMessage').value = '';
    showToast(`Broadcast sent to ${res.sent} Telegram user(s)`);
  } catch (err) {
    $('broadcastResult').textContent = '';
    showToast(err.message, true);
  } finally {
    btn.disabled = false;
  }
});

bootstrap();
