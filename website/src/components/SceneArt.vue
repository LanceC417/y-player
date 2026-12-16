<script setup>
import { computed } from 'vue';

const props = defineProps({
  scene: { type: String, default: 'sunset' },
});

const palettes = {
  sunset: { sky: '#1f2732', orb: '#ffb800', cloud: '#3d4757', far: '#27313e', near: '#171e28', ground: '#0d131b' },
  night: { sky: '#0b1220', orb: '#dbe6f5', cloud: '#243247', far: '#142033', near: '#0d1520', ground: '#070c14' },
  mountain: { sky: '#20282a', orb: '#f3efe4', cloud: '#3c4a49', far: '#2f3d3c', near: '#1b2626', ground: '#101717' },
  camp: { sky: '#211510', orb: '#ff9d3f', cloud: '#4a2e20', far: '#33211a', near: '#1c120e', ground: '#100b09' },
  sky: { sky: '#162331', orb: '#e8f1fa', cloud: '#2c4258', far: '#223a4f', near: '#142536', ground: '#0b1622' },
};

const palette = computed(() => palettes[props.scene] || palettes.sunset);
</script>

<template>
  <svg class="scene-art" viewBox="0 0 744 440" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
    <rect width="744" height="440" :fill="palette.sky" />
    <g v-if="scene === 'night'" :fill="palette.orb" opacity="0.7">
      <circle cx="92" cy="74" r="2.2" />
      <circle cx="188" cy="128" r="1.6" />
      <circle cx="300" cy="62" r="2" />
      <circle cx="410" cy="110" r="1.5" />
      <circle cx="660" cy="70" r="2" />
    </g>
    <circle cx="560" cy="118" r="32" :fill="palette.orb" />
    <g :fill="palette.cloud">
      <rect x="78" y="86" width="132" height="9" rx="4.5" />
      <rect x="132" y="106" width="74" height="9" rx="4.5" />
      <rect x="620" y="176" width="90" height="8" rx="4" />
    </g>
    <path d="M0 300 L130 232 L236 278 L352 190 L470 268 L600 214 L744 286 L744 440 L0 440 Z" :fill="palette.far" />
    <path d="M0 344 L150 306 L296 352 L440 300 L600 354 L744 320 L744 440 L0 440 Z" :fill="palette.near" />
    <rect y="410" width="744" height="30" :fill="palette.ground" />
  </svg>
</template>

<style scoped>
.scene-art {
  width: 100%;
  height: 100%;
}
</style>
