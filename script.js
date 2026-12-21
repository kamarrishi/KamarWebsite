/* =========================================================
   موقع قمر ريشي — سكربت الموقع
   1) قائمة الهاتف   2) السنة   3) الروابط التجريبية
   4) ظهور الأقسام مع التمرير   5) الهيدر وشريط التقدّم
   6) الرابط النشط في القائمة   7) زر العودة للأعلى
   8) حركة خفيفة للصورة مع الماوس
   ========================================================= */

const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

/* ---------- 1) قائمة الهاتف ---------- */
const menuToggle = document.getElementById('menuToggle');
const mainNav = document.getElementById('mainNav');

const closeNav = () => {
  mainNav.classList.remove('open');
  menuToggle.setAttribute('aria-expanded', 'false');
  menuToggle.textContent = '☰';
};

menuToggle.addEventListener('click', () => {
  const isOpen = mainNav.classList.toggle('open');
  menuToggle.setAttribute('aria-expanded', String(isOpen));
  menuToggle.textContent = isOpen ? '×' : '☰';
});

mainNav.querySelectorAll('a').forEach((link) => {
  link.addEventListener('click', closeNav);
});

document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') closeNav();
});

/* ---------- 2) السنة الحالية ---------- */
document.getElementById('year').textContent = new Date().getFullYear();

/* ---------- 3) الروابط التجريبية ---------- */
document.querySelectorAll('[data-placeholder-link]').forEach((link) => {
  link.addEventListener('click', (event) => {
    event.preventDefault();
    alert('أضيفي رابط حسابك الحقيقي قبل نشر الموقع.');
  });
});

/* ---------- 4) ظهور الأقسام مع التمرير ---------- */
const revealItems = document.querySelectorAll('[data-reveal]');

// تدرّج زمني لعناصر الشبكة الواحدة (بطاقات بجانب بعض)
document.querySelectorAll('[data-stagger]').forEach((group) => {
  group.querySelectorAll('[data-reveal]').forEach((el, i) => {
    el.style.setProperty('--rd', (i * 0.11).toFixed(2) + 's');
  });
});

if (reduceMotion || !('IntersectionObserver' in window)) {
  revealItems.forEach((el) => el.classList.add('is-visible'));
} else {
  const revealObserver = new IntersectionObserver(
    (entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) {
          entry.target.classList.add('is-visible');
          revealObserver.unobserve(entry.target);
        }
      });
    },
    { rootMargin: '0px 0px -12% 0px', threshold: 0.12 }
  );
  revealItems.forEach((el) => revealObserver.observe(el));
}

/* ---------- 5) الهيدر + شريط التقدّم ---------- */
const header = document.querySelector('.site-header');

const progressBar = document.createElement('div');
progressBar.className = 'scroll-progress';
progressBar.innerHTML = '<i></i>';
document.body.appendChild(progressBar);
const progressFill = progressBar.querySelector('i');

/* ---------- 7) زر العودة للأعلى ---------- */
const toTop = document.createElement('button');
toTop.className = 'to-top';
toTop.type = 'button';
toTop.setAttribute('aria-label', 'العودة لأعلى الصفحة');
toTop.textContent = '↑';
document.body.appendChild(toTop);
toTop.addEventListener('click', () => {
  window.scrollTo({ top: 0, behavior: reduceMotion ? 'auto' : 'smooth' });
});

/* ---------- 6) الرابط النشط ---------- */
const navLinks = [...mainNav.querySelectorAll('a[href^="#"]')];
const sections = navLinks
  .map((link) => document.querySelector(link.getAttribute('href')))
  .filter(Boolean);

let ticking = false;

const onScroll = () => {
  const y = window.scrollY;
  const max = document.documentElement.scrollHeight - window.innerHeight;

  header.classList.toggle('is-scrolled', y > 24);
  toTop.classList.toggle('is-shown', y > 520);
  progressFill.style.width = max > 0 ? ((y / max) * 100).toFixed(2) + '%' : '0%';

  // أي قسم يملأ أعلى الشاشة الآن
  let current = null;
  sections.forEach((section) => {
    if (section.getBoundingClientRect().top <= 140) current = section;
  });
  navLinks.forEach((link) => {
    link.classList.toggle(
      'is-active',
      !!current && link.getAttribute('href') === '#' + current.id
    );
  });

  ticking = false;
};

window.addEventListener(
  'scroll',
  () => {
    if (!ticking) {
      ticking = true;
      window.requestAnimationFrame(onScroll);
    }
  },
  { passive: true }
);
onScroll();

/* ---------- 8) حركة خفيفة للصورة مع الماوس (سطح المكتب فقط) ---------- */
const heroArt = document.querySelector('.hero-art');
const artFrame = document.querySelector('.art-frame');

if (heroArt && artFrame && !reduceMotion && window.matchMedia('(hover:hover)').matches) {
  heroArt.addEventListener('mousemove', (e) => {
    const r = heroArt.getBoundingClientRect();
    const dx = (e.clientX - r.left) / r.width - 0.5;
    const dy = (e.clientY - r.top) / r.height - 0.5;
    artFrame.style.transform =
      `rotate(${(2 - dx * 2.5).toFixed(2)}deg) translate(${(dx * -12).toFixed(1)}px, ${(dy * -12).toFixed(1)}px) scale(1.015)`;
  });
  heroArt.addEventListener('mouseleave', () => {
    artFrame.style.transform = '';
  });
}
