// DELETE /orders/:id — cancela un pedido. Requiere sesión.
const db = require('../db');

module.exports = function (app) {
  app.delete('/orders/:id', async (req, res) => {
    const order = await db.findOrder(req.params.id);
    if (!order) return res.status(404).json({ error: 'NOT_FOUND' });
    await db.deleteOrder(order.id);
    res.status(204).end();
  });
};
