-- Store message files privately and grant downloads only to members of the containing server.
update storage.buckets set public=false where id='gc-attachments';
drop policy if exists gc_attachments_upload on storage.objects;
drop policy if exists gc_attachments_read on storage.objects;
drop policy if exists gc_attachments_delete on storage.objects;
create policy gc_attachments_upload on storage.objects for insert to authenticated with check(
 bucket_id='gc-attachments'
 and (storage.foldername(name))[3]=(select auth.uid()::text)
 and private.gc_is_server_member(((storage.foldername(name))[1])::uuid)
);
create policy gc_attachments_read on storage.objects for select to authenticated using(
 bucket_id='gc-attachments'
 and private.gc_is_server_member(((storage.foldername(name))[1])::uuid)
);
create policy gc_attachments_delete on storage.objects for delete to authenticated using(
 bucket_id='gc-attachments'
 and (storage.foldername(name))[3]=(select auth.uid()::text)
);
