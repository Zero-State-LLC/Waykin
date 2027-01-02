import type { Store } from "../logic/storage";

/** Translate a capacity callback into a failed write. Journal owns the retry policy. */
export class StorageAdapter implements Store {
  private full = false;
  constructor(private store: GeneralDataStore) {
    store.onStoreFull = () => { this.full = true; };
  }
  getString(key: string) { return this.store.getString(key); }
  remove(key: string) { this.store.remove(key); }
  putString(key: string, data: string) {
    this.full = false;
    this.store.putString(key, data);
    if (this.full) throw new Error("ERR-PERSIST-04");
  }
}
