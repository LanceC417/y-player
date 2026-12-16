<script setup>
defineProps({
  stroke: { type: String, default: 'currentColor' },
  weight: { type: [Number, String], default: 152 },
});
</script>

<template>
  <svg viewBox="0 0 1024 1024" aria-hidden="true" focusable="false">
    <g
      :stroke="stroke"
      :stroke-width="weight"
      stroke-linecap="round"
      stroke-linejoin="round"
      fill="none"
    >
      <line x1="512" y1="477.8" x2="512" y2="732.8" />
      <line x1="512" y1="477.8" x2="291.2" y2="350.3" />
      <line x1="512" y1="477.8" x2="732.8" y2="350.3" />
    </g>
  </svg>
</template>
