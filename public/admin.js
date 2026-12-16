const TOKEN_KEY = 'memokernel_admin_token';
const THEME_KEY = 'memokernel_admin_theme';

const $ = (id) => document.getElementById(id);

const state = {
  token: localStorage.getItem(TOKEN_KEY) || '',
  user: null,
  filter: 'all',
  search: '',
  range: 'today',
  fromDate: '',
  toDate: '',
  section: 'overview',
  lastUsers: [],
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

function buildRangeQuery(extra = {}) {
  const params = new URLSearchParams({
    range: state.range,
    ...(state.range === 'custom' && state.fromDate ? { from: state.fromDate } : {}),
    ...(state.range === 'custom' && state.toDate ? { to: state.toDate } : {}),
    ...extra,
  });
  return params.toString();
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
    users: ['Users & Subscriptions', 'Filter by date/flags, switch Pro plans, suspend or export CSV'],
    broadcast: ['Telegram Broadcast Center', 'Reach connected users directly on Telegram'],
  };
  $('sectionTitle').textContent = meta[sec][0];
  $('sectionSub').textContent = meta[sec][1];
}

async function loadOverview() {
  const data = await api(`/api/admin/overview?${buildRangeQuery()}`);
  const k = data.kpis;
  const rangeLabel = data.range?.label || 'Today';

  $('kpiTotalUsers').textContent = k.totalUsers;
  $('kpiNewToday').textContent = `+${k.newUsersInRange} (${rangeLabel}) · ${k.suspendedCount || 0} suspended`;
  $('kpiProUsers').textContent = k.proUsers;
  $('kpiProBreakdown').textContent = `${k.proMonthlyCount} monthly · ${k.proYearlyCount} yearly`;
  $('kpiMrr').textContent = `$${Number(k.estimatedMrrUsd || 0).toFixed(2)}`;
  $('kpiMsgsLabel').textContent = `AI Messages (${rangeLabel})`;
  $('kpiTodayMsgs').textContent = k.messagesInRange;
  $('kpiFreeQuota').textContent = `Free limit: ${data.limits.maxDailyMessages}/day`;
  $('kpiMemRem').textContent = `${k.totalMemories} / ${k.activeReminders}`;
  $('kpiTgCount').textContent = `${k.telegramLinkedCount} Telegram linked`;
  $('kpiVault').textContent = formatBytes(k.totalVaultBytes);
  $('kpiVaultFiles').textContent = `${k.totalVaultFiles} files stored`;
  $('heavyUsersHeading').textContent = `Top Heavy AI Users (${rangeLabel})`;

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
        <span class="pill ${u.messagesInRange >= 15 ? 'pill-red' : 'pill-green'}">
          ${u.messagesInRange} msgs
        </span>
      </div>`
        )
        .join('')
    : '<p class="muted-text">No user activity in this period.</p>';
}

async function loadUsers() {
  const query = buildRangeQuery({ q: state.search, filter: state.filter });
  const data = await api(`/api/admin/users?${query}`);
  const users = data.users || [];
  state.lastUsers = users;
  const tbody = $('usersTableBody');

  if (users.length === 0) {
    tbody.innerHTML =
      '<tr><td colspan="6" style="text-align:center;color:var(--ink-muted);padding:24px;">No users match your search & date filter.</td></tr>';
    return;
  }

  tbody.innerHTML = users
    .map((u) => {
      const msgQuota =
        u.dailyLimit > 0 ? `${u.todayMessages}/${u.dailyLimit} today` : `${u.todayMessages}/∞ today`;
      const flags = u.adminFlags || [];
      const flagChips = ['vip', 'beta', 'flagged']
        .map((f) => {
          const active = flags.includes(f);
          return `<button class="flag-chip ${active ? `on-${f}` : ''}" data-toggle-flag="${escapeHtml(
            u.id
          )}" data-flag="${f}" type="button">${f.toUpperCase()}</button>`;
        })
        .join('');

      return `
        <tr style="${u.isSuspended ? 'opacity:0.65;' : ''}">
          <td class="user-cell">
            <strong>
              ${escapeHtml(u.name)} ${u.role === 'admin' ? '👑' : ''}
              ${u.isSuspended ? '<span class="pill pill-red">SUSPENDED</span>' : ''}
              ${u.telegramLinked ? '<span class="pill pill-green">TG</span>' : ''}
            </strong>
            <small>${escapeHtml(u.email)} · ${new Date(u.createdAt).toLocaleDateString()}</small>
          </td>
          <td>
            <select class="plan-select" data-plan-select="${escapeHtml(u.id)}">
              <option value="free" ${u.plan === 'free' ? 'selected' : ''}>FREE</option>
              <option value="pro_monthly" ${u.plan === 'pro_monthly' ? 'selected' : ''}>PRO MONTHLY</option>
              <option value="pro_yearly" ${u.plan === 'pro_yearly' ? 'selected' : ''}>PRO YEARLY</option>
            </select>
          </td>
          <td>
            <strong>${escapeHtml(msgQuota)}</strong>
            <div style="font-size:0.72rem;color:var(--ink-muted);">${u.rangeMessages} in period</div>
          </td>
          <td>${u.memoriesCount} mem · ${formatBytes(u.vaultBytes)}</td>
          <td><div class="flag-row">${flagChips}</div></td>
          <td>
            <div class="action-row">
              <button
                class="${u.isSuspended ? 'btn-primary' : 'btn-ghost'} btn-xs"
                data-suspend-user="${escapeHtml(u.id)}"
                data-next-suspended="${u.isSuspended ? 'false' : 'true'}"
                type="button"
              >${u.isSuspended ? 'Unsuspend' : 'Suspend'}</button>
              <button
                class="btn-danger-ghost btn-xs"
                data-delete-user="${escapeHtml(u.id)}"
                data-email="${escapeHtml(u.email)}"
                type="button"
              >Delete</button>
            </div>
          </td>
        </tr>`;
    })
    .join('');

  // Plan selector change
  tbody.querySelectorAll('[data-plan-select]').forEach((sel) => {
    sel.addEventListener('change', async () => {
      const userId = sel.dataset.planSelect;
      const plan = sel.value;
      sel.disabled = true;
      try {
        await api(`/api/admin/users/${userId}/plan`, {
          method: 'PATCH',
          body: JSON.stringify({ plan }),
        });
        showToast(`Plan updated to ${plan.replace(/_/g, ' ').toUpperCase()}`);
        await refreshAll();
      } catch (err) {
        showToast(err.message, true);
        sel.disabled = false;
      }
    });
  });

  // Flag chips toggle (VIP / Beta / Flagged)
  tbody.querySelectorAll('[data-toggle-flag]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const userId = btn.dataset.toggleFlag;
      const flag = btn.dataset.flag;
      const user = state.lastUsers.find((u) => u.id === userId);
      if (!user) return;
      const current = new Set(user.adminFlags || []);
      if (current.has(flag)) current.delete(flag);
      else current.add(flag);
      btn.disabled = true;
      try {
        await api(`/api/admin/users/${userId}/flags`, {
          method: 'PATCH',
          body: JSON.stringify({ adminFlags: Array.from(current) }),
        });
        showToast(`Updated ${flag.toUpperCase()} flag`);
        await loadUsers();
      } catch (err) {
        showToast(err.message, true);
        btn.disabled = false;
      }
    });
  });

  // Suspend / Unsuspend
  tbody.querySelectorAll('[data-suspend-user]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const userId = btn.dataset.suspendUser;
      const nextSuspended = btn.dataset.nextSuspended === 'true';
      btn.disabled = true;
      try {
        await api(`/api/admin/users/${userId}/flags`, {
          method: 'PATCH',
          body: JSON.stringify({ isSuspended: nextSuspended }),
        });
        showToast(nextSuspended ? 'User suspended' : 'User restored');
        await refreshAll();
      } catch (err) {
        showToast(err.message, true);
        btn.disabled = false;
      }
    });
  });

  // Delete user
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

function exportUsersCsv() {
  if (!state.lastUsers.length) {
    showToast('No users to export', true);
    return;
  }
  const headers = ['ID', 'Name', 'Email', 'Plan', 'Suspended', 'Flags', 'TodayMsgs', 'RangeMsgs', 'Memories', 'VaultBytes', 'Telegram', 'CreatedAt'];
  const rows = state.lastUsers.map((u) => [
    u.id,
    u.name,
    u.email,
    u.plan,
    u.isSuspended ? 'yes' : 'no',
    (u.adminFlags || []).join('|'),
    u.todayMessages,
    u.rangeMessages,
    u.memoriesCount,
    u.vaultBytes,
    u.telegramLinked ? 'yes' : 'no',
    u.createdAt,
  ]);
  const csv = [headers, ...rows]
    .map((r) => r.map((v) => `"${String(v ?? '').replace(/"/g, '""')}"`).join(','))
    .join('\n');
  const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `memokernel-users-${state.range}.csv`;
  a.click();
  URL.revokeObjectURL(url);
  showToast(`Exported ${state.lastUsers.length} users to CSV`);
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
$('exportCsvBtn').addEventListener('click', () => exportUsersCsv());

// Global Date Range Pills
document.querySelectorAll('.range-pill').forEach((pill) => {
  pill.addEventListener('click', () => {
    state.range = pill.dataset.range;
    document.querySelectorAll('.range-pill').forEach((p) => p.classList.toggle('active', p === pill));
    const isCustom = state.range === 'custom';
    $('customDateInputs').classList.toggle('hidden', !isCustom);
    if (!isCustom) {
      refreshAll();
    }
  });
});

$('applyCustomDateBtn').addEventListener('click', () => {
  state.fromDate = $('dateFrom').value;
  state.toDate = $('dateTo').value;
  if (!state.fromDate || !state.toDate) {
    showToast('Select both From and To dates', true);
    return;
  }
  refreshAll();
});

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
