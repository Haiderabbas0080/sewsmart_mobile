'use strict';

// In-memory data store. It stands in for MongoDB until the team sets up the
// database, so all data is lost when the server stops and the seed data is
// loaded again on start.
//
// Every method that reads or writes is async on purpose. Code written as
// `await store.collection('orders').find({ customer_id: id })` keeps its shape
// when a collection moves to a Mongoose model later.
//
// Documents are plain objects with a string `id` and snake_case fields, the
// same shape the API sends. Reads return copies, so changing a returned object
// does not change the stored one. Use updateById to save a change.

const copy = (value) => (value == null ? value : structuredClone(value));

// A filter is an object of fields that must be equal, or a function that
// receives a document and returns true to keep it. Fields set to undefined are
// ignored, so optional query parameters can be passed straight through:
// `find({ status: req.query.status })`.
function matches(doc, filter) {
  if (!filter) return true;
  if (typeof filter === 'function') return Boolean(filter(doc));
  return Object.entries(filter).every(([key, value]) => value === undefined || doc[key] === value);
}

class Collection {
  #docs = new Map();

  constructor(name) {
    this.name = name;
  }

  async find(filter) {
    const result = [];
    for (const doc of this.#docs.values()) {
      if (matches(doc, filter)) result.push(copy(doc));
    }
    return result;
  }

  async findOne(filter) {
    for (const doc of this.#docs.values()) {
      if (matches(doc, filter)) return copy(doc);
    }
    return null;
  }

  async findById(id) {
    return copy(this.#docs.get(id) ?? null);
  }

  async count(filter) {
    let total = 0;
    for (const doc of this.#docs.values()) {
      if (matches(doc, filter)) total += 1;
    }
    return total;
  }

  async insert(doc) {
    if (!doc || typeof doc.id !== 'string' || doc.id === '') {
      throw new Error(`${this.name}: a document needs a string id`);
    }
    if (this.#docs.has(doc.id)) {
      throw new Error(`${this.name}: the id ${doc.id} is already used`);
    }
    this.#docs.set(doc.id, copy(doc));
    return copy(doc);
  }

  async insertMany(docs) {
    const saved = [];
    for (const doc of docs) saved.push(await this.insert(doc));
    return saved;
  }

  // Merges `changes` into the stored document. Returns the updated document, or
  // null when there is no document with that id. The id cannot be changed.
  async updateById(id, changes) {
    const current = this.#docs.get(id);
    if (!current) return null;
    const updated = { ...current, ...copy(changes), id };
    this.#docs.set(id, updated);
    return copy(updated);
  }

  async deleteById(id) {
    return this.#docs.delete(id);
  }

  async deleteMany(filter) {
    let removed = 0;
    for (const [id, doc] of this.#docs) {
      if (matches(doc, filter)) {
        this.#docs.delete(id);
        removed += 1;
      }
    }
    return removed;
  }

  // Values of one field across all documents, without copying. Used by the ID
  // generator, which must not wait.
  valuesOf(field) {
    const values = [];
    for (const doc of this.#docs.values()) values.push(doc[field]);
    return values;
  }

  clear() {
    this.#docs.clear();
  }
}

class Store {
  #collections = new Map();

  collection(name) {
    if (!this.#collections.has(name)) this.#collections.set(name, new Collection(name));
    return this.#collections.get(name);
  }

  // Empties every collection. Used before seeding and between tests.
  reset() {
    for (const collection of this.#collections.values()) collection.clear();
  }
}

// One store for the whole process.
module.exports = new Store();
