// Year
document.getElementById('yr').textContent = new Date().getFullYear();

// Contact form — replace with the contact_endpoint output from terraform apply
const API_GATEWAY_URL = 'https://pxg8kl937a.execute-api.us-east-1.amazonaws.com/contact';

async function submitForm(e) {
  e.preventDefault();
  const btn = document.getElementById('submitBtn');
  const status = document.getElementById('formStatus');
  const name = document.getElementById('cf-name').value.trim();
  const email = document.getElementById('cf-email').value.trim();
  const phone = document.getElementById('phone').value.trim();
  const message = document.getElementById('cf-msg').value.trim();

  if (!name || !email || !message) {
    status.textContent = '✗ Please fill in your name, email, and message.';
    status.className = 'form-status error';
    status.style.display = 'block';
    return;
  }

  btn.textContent = 'Sending...';
  btn.disabled = true;
  status.style.display = 'none';

  try {
    const res = await fetch(API_GATEWAY_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ name, email, phone, message, company_website: '' })
    });
    const data = await res.json();
    if (res.ok && data.ok) {
      status.textContent = '✓ Message sent! I will get back to you within 24 hours.';
      status.className = 'form-status success';
      document.getElementById('contactForm').reset();
      document.getElementById('msgCount').textContent = '0';
    } else {
      throw new Error(data.message || 'Server error');
    }
  } catch (err) {
    status.textContent = '✗ ' + (err.message || 'Something went wrong. Please email me directly at bpbrinson@brinovax.com');
    status.className = 'form-status error';
  }

  status.style.display = 'block';
  btn.textContent = 'Send Message';
  btn.disabled = false;
}

// Character counter for message textarea
const msgField = document.getElementById('cf-msg');
const msgCount = document.getElementById('msgCount');
if (msgField && msgCount) {
  msgField.addEventListener('input', () => {
    msgCount.textContent = msgField.value.length;
  });
}

// Smooth scroll for all in-page anchor links
document.querySelectorAll('a[href^="#"]').forEach(a => {
  a.addEventListener('click', e => {
    const href = a.getAttribute('href');
    if (href === '#' || href.length < 2) return;
    const target = document.querySelector(href);
    if (target) { e.preventDefault(); target.scrollIntoView({ behavior: 'smooth' }); }
    document.querySelector('.nav-links')?.classList.remove('open');
  });
});

// Mobile nav — sync aria-expanded
const navToggle = document.querySelector('.nav-toggle');
const navLinks = document.querySelector('.nav-links');
if (navToggle && navLinks) {
  navToggle.addEventListener('click', () => {
    const isOpen = navLinks.classList.contains('open');
    navToggle.setAttribute('aria-expanded', String(isOpen));
  });
}

// Keyboard nav on project cards — Enter / Space
document.querySelectorAll('.project-card[role="link"]').forEach(card => {
  const href = card.dataset.href;
  if (!href) return;
  card.addEventListener('click', () => { window.location.href = href; });
  card.addEventListener('keydown', e => {
    if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault();
      window.location.href = href;
    }
  });
});

// Fade-in on scroll
const fadeObserver = new IntersectionObserver(entries => {
  entries.forEach(entry => {
    if (entry.isIntersecting) {
      entry.target.style.opacity = '1';
      entry.target.style.transform = 'translateY(0)';
      fadeObserver.unobserve(entry.target);
    }
  });
}, { threshold: 0.1 });

document.querySelectorAll('.stat-card, .project-card, .tl-card, .skill-card, .cert-card, .focus-strip').forEach(el => {
  el.style.opacity = '0';
  el.style.transform = 'translateY(20px)';
  el.style.transition = 'opacity 0.5s ease, transform 0.5s ease';
  fadeObserver.observe(el);
});

// Animated stat counters
const formatCount = (val, suffix, decimals, abbr) => {
  let display;
  if (abbr === 'k' && val >= 1000) {
    display = (val / 1000).toFixed(val % 1000 === 0 ? 0 : 1) + 'K';
  } else if (decimals) {
    display = val.toFixed(decimals);
  } else {
    display = Math.floor(val).toLocaleString();
  }
  return display + (suffix || '');
};

const countObserver = new IntersectionObserver(entries => {
  entries.forEach(entry => {
    if (!entry.isIntersecting) return;
    const el = entry.target;
    const target = parseFloat(el.dataset.count);
    const decimals = parseInt(el.dataset.decimals || '0', 10);
    const suffix = el.dataset.suffix || '';
    const abbr = el.dataset.abbr || '';
    const duration = 1400;
    const start = performance.now();
    const step = now => {
      const t = Math.min(1, (now - start) / duration);
      const eased = 1 - Math.pow(1 - t, 3);
      const current = target * eased;
      el.textContent = formatCount(current, suffix, decimals, abbr);
      if (t < 1) requestAnimationFrame(step);
      else el.textContent = formatCount(target, suffix, decimals, abbr);
    };
    requestAnimationFrame(step);
    countObserver.unobserve(el);
  });
}, { threshold: 0.5 });

document.querySelectorAll('.stat-value[data-count]').forEach(el => countObserver.observe(el));

// Nav shadow on scroll
const nav = document.querySelector('nav');
if (nav) {
  const onScroll = () => {
    if (window.scrollY > 20) nav.classList.add('scrolled');
    else nav.classList.remove('scrolled');
  };
  window.addEventListener('scroll', onScroll, { passive: true });
  onScroll();
}
