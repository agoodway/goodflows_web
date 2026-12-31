## ADDED Requirements

### Requirement: The test database pool waits up to 5 seconds for a connection
Refs: D5, G2
In the test environment, the repo's sandbox pool SHALL set `queue_target` to 5000 ms and `queue_interval` to 10000 ms.
