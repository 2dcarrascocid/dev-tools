// Acceso a datos simulado: el banco evalúa a los roles, no al motor.
module.exports = {
  query: async () => [],
  findUser: async (id) => ({ id, name: 'x', role: 'user', is_admin: false }),
  saveUser: async () => {},
  findOrder: async (id) => ({ id, user_id: 7 }),
  deleteOrder: async () => {},
};
