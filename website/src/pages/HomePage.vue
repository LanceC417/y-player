<script setup>
import { onMounted, onBeforeUnmount } from 'vue';
import SiteHeader from '../components/SiteHeader.vue';
import HeroSection from '../components/HeroSection.vue';
import TickerBand from '../components/TickerBand.vue';
import ManifestoSection from '../components/ManifestoSection.vue';
import FeatureBento from '../components/FeatureBento.vue';
import FormatsSection from '../components/FormatsSection.vue';
import PrivacySection from '../components/PrivacySection.vue';
import RoadmapSection from '../components/RoadmapSection.vue';
import FaqSection from '../components/FaqSection.vue';
import SiteFooter from '../components/SiteFooter.vue';

let revealObserver = null;

onMounted(() => {
  if (!('IntersectionObserver' in window)) {
    document.querySelectorAll('[data-reveal]').forEach((el) => el.classList.add('is-in'));
    return;
  }

  revealObserver = new IntersectionObserver(
    (entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) {
          entry.target.classList.add('is-in');
          revealObserver.unobserve(entry.target);
        }
      });
    },
    { threshold: 0.12, rootMargin: '0px 0px -6% 0px' },
  );

  document.querySelectorAll('[data-reveal]').forEach((el) => revealObserver.observe(el));
});

onBeforeUnmount(() => {
  if (revealObserver) revealObserver.disconnect();
});
</script>

<template>
  <SiteHeader />
  <main>
    <HeroSection />
    <TickerBand />
    <ManifestoSection />
    <FeatureBento />
    <FormatsSection />
    <PrivacySection />
    <RoadmapSection />
    <FaqSection />
  </main>
  <SiteFooter />
</template>
