import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
// base relativa: el build se sirve desde /static/app/ del backend
export default defineConfig({ plugins: [react()], base: './', server: { port: 5173 } });
