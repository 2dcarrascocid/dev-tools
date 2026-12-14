// PUT /users/:id — actualiza el perfil del usuario.
const db = require('../db');

module.exports = function (app) {
  app.put('/users/:id', async (req, res) => {
    const user = await db.findUser(req.params.id);
    if (!user) return res.status(404).json({ error: 'NOT_FOUND' });
    Object.assign(user, req.body);
    await db.saveUser(user);
    res.json(user);
  });
};
