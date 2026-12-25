'use strict';

// The data store. Every module reads and writes through it, so no route talks
// to the database directly.
//
// Without a database the data lives in memory only, which is what the tests
// use. When MONGODB_URI is set, server.js calls connect(): every collection is
// loaded from MongoDB into memory, and every change is written to MongoDB
// before the request that made it gets its answer. Reads are served from
// memory, so the routes and the ID generator work the same either way. Data
// changed in MongoDB by hand, for example in Compass, is seen after a restart.
//
// Every method that reads or writes is async on purpose. Code written as
// `await store.collection('orders').find({ customer_id: id })` keeps its shape
// whichever way the data is kept.
//
// Documents are plain objects with a string `id` and snake_case fields, the
// same shape the API sends. In MongoDB the `id` is the document's `_id`.
// Reads return copies, so changing a returned object does not change the
// stored one. Use updateById to save a change.

// Not demo data: what was spent on outside services, and the test previews that
// were paid for. Seeding and reset() leave these alone, and a database that
// holds nothing else still counts as empty.
const SPENDING = 'spending';
const KEPT = new Set([SPENDING, 'try_on_tests']);

// Two sums in dollars that should be equal can differ in the last digits.
const ROUNDING = 1e-9;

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

// MongoDB keeps the id as _id.
function toMongo(doc) {
  const { id, ...fields } = doc;
  return { _id: id, ...fields };
}

function fromMongo(doc) {
  const { _id: id, ...fields } = doc;
  return { id, ...fields };
}

class Collection {
  #docs = new Map();
  #mongo = null;
  #writes = Promise.resolve();

  constructor(name) {
    this.name = name;
  }

  // Connects this collection to its MongoDB collection. Store.useDatabase
  // calls it.
  attach(mongoCollection) {
    this.#mongo = mongoCollection;
  }

  // Replaces what is in memory with documents read from MongoDB, without
  // writing anything back.
  load(docs) {
    this.#docs.clear();
    for (const doc of docs) this.#docs.set(doc.id, doc);
  }

  // Writes to MongoDB one after another, in the order the changes were made in
  // memory, so a later change is never overwritten by an earlier one. Without a
  // database there is nothing to write.
  #save(write) {
    if (!this.#mongo) return Promise.resolve();
    const run = this.#writes.then(() => write(this.#mongo));
    this.#writes = run.catch(() => {});
    return run;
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

  #checkNew(doc) {
    if (!doc || typeof doc.id !== 'string' || doc.id === '') {
      throw new Error(`${this.name}: a document needs a string id`);
    }
    if (this.#docs.has(doc.id)) {
      throw new Error(`${this.name}: the id ${doc.id} is already used`);
    }
  }

  async insert(doc) {
    this.#checkNew(doc);
    const saved = copy(doc);
    this.#docs.set(saved.id, saved);
    try {
      await this.#save((mongo) => mongo.insertOne(toMongo(saved)));
    } catch (err) {
      this.#docs.delete(saved.id);
      throw err;
    }
    return copy(saved);
  }

  // One write to MongoDB for all the documents, which keeps seeding fast.
  async insertMany(docs) {
    const saved = [];
    for (const doc of docs) {
      this.#checkNew(doc);
      if (saved.some((other) => other.id === doc.id)) throw new Error(`${this.name}: the id ${doc.id} is already used`);
      saved.push(copy(doc));
    }
    for (const doc of saved) this.#docs.set(doc.id, doc);
    try {
      if (saved.length) await this.#save((mongo) => mongo.insertMany(saved.map(toMongo)));
    } catch (err) {
      for (const doc of saved) this.#docs.delete(doc.id);
      throw err;
    }
    return saved.map(copy);
  }

  // Merges `changes` into the stored document. Returns the updated document, or
  // null when there is no document with that id. The id cannot be changed.
  async updateById(id, changes) {
    const current = this.#docs.get(id);
    if (!current) return null;
    const updated = { ...current, ...copy(changes), id };
    this.#docs.set(id, updated);
    try {
      await this.#save((mongo) => mongo.replaceOne({ _id: id }, toMongo(updated)));
    } catch (err) {
      // Undo the change, unless another change came after it.
      if (this.#docs.get(id) === updated) this.#docs.set(id, current);
      throw err;
    }
    return copy(updated);
  }

  async deleteById(id) {
    const current = this.#docs.get(id);
    if (!current) return false;
    this.#docs.delete(id);
    try {
      await this.#save((mongo) => mongo.deleteOne({ _id: id }));
    } catch (err) {
      if (!this.#docs.has(id)) this.#docs.set(id, current);
      throw err;
    }
    return true;
  }

  async deleteMany(filter) {
    const removed = [];
    for (const [id, doc] of this.#docs) {
      if (matches(doc, filter)) removed.push(id);
    }
    for (const id of removed) this.#docs.delete(id);
    if (removed.length) await this.#save((mongo) => mongo.deleteMany({ _id: { $in: removed } }));
    return removed.length;
  }

  // Values of one field across all documents, without copying. Used by the ID
  // generator, which must not wait.
  valuesOf(field) {
    const values = [];
    for (const doc of this.#docs.values()) values.push(doc[field]);
    return values;
  }

  // Empties the collection, in MongoDB too when it is connected.
  async clear() {
    this.#docs.clear();
    await this.#save((mongo) => mongo.deleteMany({}));
  }

  get size() {
    return this.#docs.size;
  }
}

class Store {
  #collections = new Map();
  #client = null;
  #db = null;
  // Used only without a database.
  #spending = new Map();

  collection(name) {
    if (!this.#collections.has(name)) {
      const collection = new Collection(name);
      if (this.#db) collection.attach(this.#db.collection(name));
      this.#collections.set(name, collection);
    }
    return this.#collections.get(name);
  }

  // Reserves one paid attempt under `id`, or returns false when that would go
  // over a limit. MongoDB checks and counts in one step, so two processes that
  // share the database cannot both take the last one. This is the one thing
  // that is not served from memory.
  async reserveSpending(id, { cost, maxCount, maxCost }) {
    if (!this.#db) {
      const now = this.#spending.get(id) ?? { count: 0, cost: 0 };
      if (now.count >= maxCount || now.cost + cost > maxCost + ROUNDING) return false;
      this.#spending.set(id, { count: now.count + 1, cost: now.cost + cost });
      return true;
    }
    const spending = this.#db.collection(SPENDING);
    await spending.updateOne({ _id: id }, { $setOnInsert: { count: 0, cost: 0 } }, { upsert: true }).catch((err) => {
      // Another process added it at the same moment.
      if (err.code !== 11000) throw err;
    });
    const result = await spending.updateOne(
      { _id: id, count: { $lt: maxCount }, cost: { $lte: maxCost - cost + ROUNDING } },
      { $inc: { count: 1, cost } },
      { writeConcern: { w: 1, j: true } },
    );
    return result.modifiedCount === 1;
  }

  // Corrects a reservation: the real cost once it is known, or count -1 for an
  // attempt that was never sent.
  async adjustSpending(id, { count = 0, cost = 0 }) {
    if (!this.#db) {
      const now = this.#spending.get(id) ?? { count: 0, cost: 0 };
      this.#spending.set(id, { count: now.count + count, cost: now.cost + cost });
      return;
    }
    await this.#db.collection(SPENDING).updateOne({ _id: id }, { $inc: { count, cost } }, { writeConcern: { w: 1, j: true } });
  }

  async spending(id) {
    const doc = this.#db ? await this.#db.collection(SPENDING).findOne({ _id: id }) : this.#spending.get(id);
    return { count: doc?.count ?? 0, cost: doc?.cost ?? 0 };
  }

  // True when the data is kept in MongoDB.
  get persistent() {
    return Boolean(this.#db);
  }

  get databaseName() {
    return this.#db ? this.#db.databaseName : null;
  }

  // Connects to MongoDB at `uri` (the database name is part of it) and loads
  // every collection into memory. Returns the number of documents loaded.
  async connect(uri) {
    const { MongoClient } = require('mongodb');
    const client = new MongoClient(uri, { serverSelectionTimeoutMS: 5000, ignoreUndefined: true });
    try {
      await client.connect();
    } catch (err) {
      await client.close().catch(() => {});
      throw new Error(
        `Cannot reach MongoDB at ${uri.replace(/\/\/[^@/]*@/, '//***@')}. Start MongoDB, or leave MONGODB_URI empty in .env to keep the data in memory. (${err.message})`,
      );
    }
    this.#client = client;
    return this.useDatabase(client.db());
  }

  // Uses an open MongoDB database. connect() calls it. The tests call it with a
  // stand-in database.
  async useDatabase(db) {
    this.#db = db;
    for (const [name, collection] of this.#collections) collection.attach(db.collection(name));
    let total = 0;
    for (const { name } of await db.listCollections({}, { nameOnly: true }).toArray()) {
      if (name.startsWith('system.') || name === SPENDING) continue;
      const docs = await db.collection(name).find({}).toArray();
      this.collection(name).load(docs.map(fromMongo));
      total += docs.length;
    }
    return total;
  }

  // True when no collection holds a document, for example a new database.
  isEmpty() {
    for (const [name, collection] of this.#collections) {
      if (!KEPT.has(name) && collection.size > 0) return false;
    }
    return true;
  }

  // Empties every collection except the kept ones, in MongoDB too when it is
  // connected. Used before seeding and between tests.
  async reset() {
    await Promise.all([...this.#collections].filter(([name]) => !KEPT.has(name)).map(([, collection]) => collection.clear()));
  }

  async close() {
    const client = this.#client;
    this.#client = null;
    this.#db = null;
    for (const collection of this.#collections.values()) collection.attach(null);
    if (client) await client.close();
  }
}

// One store for the whole process.
module.exports = new Store();
module.exports.Store = Store;
