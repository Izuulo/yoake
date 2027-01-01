import { mount } from 'svelte';
import './app.css';
import App from './App.svelte';
import { applyOpacity, savedOpacity } from './lib/appearance';
import { startTheme } from './lib/theme';

applyOpacity(savedOpacity());

mount(App, { target: document.getElementById('app')! });
startTheme().catch((err) => console.error('theme', err));
