import { deleteConversation, listConversations, renameConversation, type Conversation } from './history';

/**
 * The saved conversation list, shared by everything that shows history
 * (the sidebar now, the Ctrl+K palette later).
 */
class Conversations {
  list = $state<Conversation[]>([]);
  error = $state('');
  loaded = $state(false);

  async refresh() {
    try {
      this.list = await listConversations();
      this.error = '';
    } catch (e) {
      this.error = String(e);
    } finally {
      this.loaded = true;
    }
  }

  async remove(id: number) {
    try {
      await deleteConversation(id);
      this.list = this.list.filter((c) => c.id !== id);
      this.error = '';
    } catch (e) {
      this.error = String(e);
    }
  }

  async rename(id: number, title: string) {
    try {
      await renameConversation(id, title);
      await this.refresh();
    } catch (e) {
      this.error = String(e);
    }
  }
}

export const conversations = new Conversations();
