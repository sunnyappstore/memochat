/**
 * MemoKernel Global Web Localization (10 major languages + Auto-Detect + Arabic RTL).
 * Lightweight, zero-dependency, single source of truth.
 */
(function () {
  const STORAGE_KEY = 'memokernel_web_lang';
  const RTL_LANGS = new Set(['ar']);

  const DICT = {
    en: {
      hero_badge: '🌿 AI Second Brain · Persistent Memory · GDPR Compliant',
      sign_in: 'Sign In',
      create_account: 'Create Account',
      email_label: 'Email Address',
      password_label: 'Password',
      full_name_label: 'Full Name',
      subscription_plan: 'Subscription Plan',
      get_google_play: '📱 Get on Google Play',
      app_store: '🍎 App Store',
      send_btn: 'Send',
      workspace_title: 'Second Brain Workspace',
      tab_memory: 'Memory',
      tab_remind: 'Remind',
      tab_vault: 'Vault',
      tab_finance: 'Finance',
      tab_hub: 'Hub',
    },
    bn: {
      hero_badge: '🌿 AI সেকেন্ড ব্রেইন · স্থায়ী মেমোরি · GDPR সুরক্ষিত',
      sign_in: 'সাইন ইন',
      create_account: 'অ্যাকাউন্ট খুলুন',
      email_label: 'ইমেইল ঠিকানা',
      password_label: 'পাসওয়ার্ড',
      full_name_label: 'পুরো নাম',
      subscription_plan: 'সাবস্ক্রিপশন প্ল্যান',
      get_google_play: '📱 Google Play-তে নিন',
      app_store: '🍎 App Store',
      send_btn: 'পাঠান',
      workspace_title: 'সেকেন্ড ব্রেইন ওয়ার্কস্পেস',
      tab_memory: 'মেমোরি',
      tab_remind: 'রিমাইন্ডার',
      tab_vault: 'ভল্ট',
      tab_finance: 'ফাইন্যান্স',
      tab_hub: 'হাব',
    },
    ar: {
      hero_badge: '🌿 العقل الثاني بالذكاء الاصطناعي · ذاكرة دائمة',
      sign_in: 'تسجيل الدخول',
      create_account: 'إنشاء حساب',
      email_label: 'البريد الإلكتروني',
      password_label: 'كلمة المرور',
      full_name_label: 'الاسم الكامل',
      subscription_plan: 'خطة الاشتراك',
      get_google_play: '📱 احصل عليه من Google Play',
      app_store: '🍎 App Store',
      send_btn: 'إرسال',
      workspace_title: 'مساحة العقل الثاني',
      tab_memory: 'الذاكرة',
      tab_remind: 'التذكيرات',
      tab_vault: 'الخزنة',
      tab_finance: 'المالية',
      tab_hub: 'المركز',
    },
    es: {
      hero_badge: '🌿 Segundo Cerebro IA · Memoria Persistente',
      sign_in: 'Iniciar sesión',
      create_account: 'Crear cuenta',
      email_label: 'Correo electrónico',
      password_label: 'Contraseña',
      full_name_label: 'Nombre completo',
      subscription_plan: 'Plan de suscripción',
      get_google_play: '📱 Disponible en Google Play',
      app_store: '🍎 App Store',
    },
    hi: {
      hero_badge: '🌿 AI सेकंड ब्रेन · स्थायी मेमोरी · GDPR सुरक्षित',
      sign_in: 'साइन इन',
      create_account: 'खाता बनाएं',
      email_label: 'ईमेल पता',
      password_label: 'पासवर्ड',
      full_name_label: 'पूरा नाम',
      subscription_plan: 'सब्सक्रिप्शन प्लान',
      get_google_play: '📱 Google Play से डाउनलोड करें',
      app_store: '🍎 App Store',
    },
    fr: {
      hero_badge: '🌿 Second Cerveau IA · Mémoire Persistante',
      sign_in: 'Connexion',
      create_account: 'Créer un compte',
      email_label: 'Adresse e-mail',
      password_label: 'Mot de passe',
      full_name_label: 'Nom complet',
      subscription_plan: 'Abonnement',
      get_google_play: '📱 Sur Google Play',
      app_store: '🍎 App Store',
    },
    de: {
      hero_badge: '🌿 KI Second Brain · Dauerhafter Speicher',
      sign_in: 'Anmelden',
      create_account: 'Konto erstellen',
      email_label: 'E-Mail-Adresse',
      password_label: 'Passwort',
      full_name_label: 'Vollständiger Name',
      subscription_plan: 'Abonnement',
      get_google_play: '📱 Bei Google Play',
      app_store: '🍎 App Store',
    },
    pt: {
      hero_badge: '🌿 Segundo Cérebro IA · Memória Persistente',
      sign_in: 'Entrar',
      create_account: 'Criar conta',
      email_label: 'E-mail',
      password_label: 'Senha',
      full_name_label: 'Nome completo',
      subscription_plan: 'Plano de Assinatura',
      get_google_play: '📱 No Google Play',
      app_store: '🍎 App Store',
    },
    id: {
      hero_badge: '🌿 AI Second Brain · Memori Permanen',
      sign_in: 'Masuk',
      create_account: 'Buat Akun',
      email_label: 'Alamat Email',
      password_label: 'Kata Sandi',
      full_name_label: 'Nama Lengkap',
      subscription_plan: 'Paket Langganan',
      get_google_play: '📱 Dapatkan di Google Play',
      app_store: '🍎 App Store',
    },
    zh: {
      hero_badge: '🌿 AI 第二大脑 · 持久记忆 · 隐私安全',
      sign_in: '登录',
      create_account: '创建账号',
      email_label: '电子邮箱',
      password_label: '密码',
      full_name_label: '姓名',
      subscription_plan: '订阅计划',
      get_google_play: '📱 前往 Google Play',
      app_store: '🍎 App Store',
    },
  };

  function detectLang() {
    const saved = localStorage.getItem(STORAGE_KEY);
    if (saved && DICT[saved]) return saved;
    const nav = (navigator.language || 'en').slice(0, 2).toLowerCase();
    return DICT[nav] ? nav : 'en';
  }

  function applyLang(code) {
    const lang = DICT[code] ? code : 'en';
    document.documentElement.lang = lang;
    document.documentElement.dir = RTL_LANGS.has(lang) ? 'rtl' : 'ltr';
    const map = DICT[lang];
    document.querySelectorAll('[data-i18n]').forEach((el) => {
      const key = el.getAttribute('data-i18n');
      if (key && map[key]) {
        el.textContent = map[key];
      }
    });
    document.querySelectorAll('.web-lang-select').forEach((sel) => {
      sel.value = lang;
    });
  }

  window.MemoKernelI18n = {
    setLanguage(code) {
      localStorage.setItem(STORAGE_KEY, code);
      applyLang(code);
    },
    getLanguage: detectLang,
  };

  document.addEventListener('DOMContentLoaded', () => {
    const initial = detectLang();
    applyLang(initial);
    document.querySelectorAll('.web-lang-select').forEach((sel) => {
      sel.addEventListener('change', (e) => {
        window.MemoKernelI18n.setLanguage(e.target.value);
      });
    });
  });
})();
