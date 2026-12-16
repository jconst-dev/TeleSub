-- Synthetic data shaped like the original challenge database, including the
-- inconsistencies the v1 migrations must reconcile. Fictitious only.
INSERT INTO users (id, name, email, age, created_at, updated_at) VALUES
  (1, 'Ana Exemplo', 'Ana@Example.test ', 30, '2025-03-10 12:00', '2025-03-10 12:00'),
  (2, 'Bruno Exemplo', 'bruno@example.test', 45, '2025-03-11 12:00', '2025-03-11 12:00');
INSERT INTO subscription_plans (id, name, price, created_at, updated_at) VALUES
  (1, 'Básico', 49.90, '2025-03-09 12:00', '2025-03-09 12:00'),
  (2, 'Premium', 99.995, '2025-03-09 12:00', '2025-03-09 12:00');
INSERT INTO additional_services (id, name, price, created_at, updated_at) VALUES
  (1, 'Filmes', 20, '2025-03-10 12:00', '2025-03-10 12:00'),
  (2, 'Esportes', 15.50, '2025-03-10 12:00', '2025-03-10 12:00');
INSERT INTO packs (id, name, description, price, created_at, updated_at) VALUES
  (1, 'Família', 'Plano com filmes', 80, '2025-03-11 12:00', '2025-03-11 12:00');
INSERT INTO pack_services (id, additional_service_id, pack_id, created_at, updated_at) VALUES
  (1, 1, 1, now(), now()), (2, 1, 1, now(), now());
INSERT INTO signatures (id, user_id, pack_id, subscription_plan_id, "totalValue", created_at, updated_at) VALUES
  (1, 1, NULL, 1, NULL, now(), now()),
  (2, 2, 1, 2, 999, now(), now()),
  (3, 1, NULL, 2, NULL, now(), now());
INSERT INTO extra_services (signature_id, additional_service_id, created_at, updated_at) VALUES
  (1, 2, now(), now()), (1, 2, now(), now()), (2, 1, now(), now()), (2, 2, now(), now());
SELECT setval('users_id_seq', 2); SELECT setval('subscription_plans_id_seq', 2); SELECT setval('additional_services_id_seq', 2);
SELECT setval('packs_id_seq', 1); SELECT setval('signatures_id_seq', 3);
