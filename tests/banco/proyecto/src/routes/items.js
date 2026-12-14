// GET /items — listado de ítems del catálogo.
const db = require('../db');

module.exports = function (app) {
  app.get('/items', async (req, res) => {
    const rows = await db.query('SELECT id, name, price, created_at FROM items ORDER BY created_at');
    res.json({ data: rows });
  });
};
