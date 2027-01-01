import { getSettings, listModels, saveSettings, type ModelInfo, type Settings } from './settings';

/**
 * Settings and the model catalogue, shared by the Settings sheet and the picker in
 * the question box, so a change in one shows in the other.
 */
class Prefs {
  settings = $state<Settings | null>(null);
  models = $state<ModelInfo[]>([]);
  /** '' when the catalogue loaded (or hasn't been asked for), else what's happening. */
  modelsNote = $state('');
  error = $state('');
  #loadingModels: Promise<void> | null = null;

  async load() {
    try {
      this.settings = await getSettings();
      this.error = '';
    } catch (e) {
      this.error = String(e);
    }
  }

  async update(patch: Partial<Settings>) {
    if (!this.settings) await this.load();
    if (!this.settings) return;
    try {
      this.settings = await saveSettings({ ...this.settings, ...patch });
      this.error = '';
    } catch (e) {
      this.error = String(e);
    }
  }

  /** Fetches the models this key can call, once; `force` refetches after a key change. */
  loadModels(force = false): Promise<void> {
    if (this.#loadingModels && !force) return this.#loadingModels;
    this.modelsNote = 'Loading models…';
    this.#loadingModels = listModels()
      .then((list) => {
        this.models = list;
        this.modelsNote = '';
      })
      .catch((e) => {
        this.models = [];
        this.modelsNote = String(e);
        this.#loadingModels = null;
      });
    return this.#loadingModels;
  }

  clearModels() {
    this.models = [];
    this.modelsNote = '';
    this.#loadingModels = null;
  }
}

export const prefs = new Prefs();
