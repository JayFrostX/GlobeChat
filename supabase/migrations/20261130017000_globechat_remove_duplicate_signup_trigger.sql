-- The existing gc_on_auth_user_created trigger already invokes gc_handle_new_user.
-- Keep a single trigger for each new Supabase Auth account.
drop trigger if exists on_auth_user_created_gc_profile on auth.users;
