

-- SCHOOL MANAGEMENT SYSTEM
-- STAGE 3: INITIAL ADMINISTRATOR SETUP

INSERT INTO public.profiles (
    id,
    full_name,
    account_status
)
VALUES (
    'e0b041af-494e-4658-af05-0a4a5a457388',
    'Dahiru Sule',
    'active'
)
ON CONFLICT (id) DO UPDATE
SET full_name = EXCLUDED.full_name,
    account_status = 'active';

INSERT INTO public.user_role_assignments (
    user_id,
    role_id
)
SELECT
    'e0b041af-494e-4658-af05-0a4a5a457388'::uuid,
    id
FROM public.role_catalog
WHERE role_code = 'admin'
ON CONFLICT (user_id, role_id) DO NOTHING;

SELECT 'Administrator setup completed' AS result;
