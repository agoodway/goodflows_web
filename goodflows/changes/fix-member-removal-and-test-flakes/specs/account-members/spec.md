## ADDED Requirements

### Requirement: Removing a member deletes their API keys before their membership
Refs: D1, D2, D4, D10, D12, G1
Removing a member from an account SHALL delete every API key the membership owns, in every project of the account and whatever the key's status, in the same transaction as the membership and after locking the membership row, before it deletes the membership row. Removal SHALL succeed whatever order the database runs its foreign key actions in.

### Requirement: Records a removed member wrote keep their content with the author cleared
Refs: D3, G1
After a member is removed, every record the member or one of their API keys wrote, other than their pending stored-change pushes, which removal ends as it does today, SHALL still exist with its content unchanged and its member and key author fields cleared. This SHALL hold for records written in the same transaction as the removal.

### Requirement: A removal that fails changes nothing
Refs: D9, A2
When any step of removing a member fails, the removal SHALL roll back entirely: the membership, its API keys and the records it wrote SHALL stay as they were, and the caller SHALL get the error.
