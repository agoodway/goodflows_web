## ADDED Requirements

### Requirement: Tags are created per project with a name and a color
Refs: D5, D6, D7, D17, D19, D33, D35, D38, G3
`POST /api/v1/projects/:project/tags` SHALL take a JSON body with `name` and an optional `color` and no other key, require an `sk_` key of the account, and create a tag of the project, answering `201` with its `name` and `color`. `name` SHALL be 1 to 50 characters after trimming, with no control characters, no commas, and not made only of `.` characters, stored trimmed. `color` SHALL be one of `gray`, `red`, `orange`, `yellow`, `green`, `teal`, `blue`, `purple` and `pink`, and `gray` when not sent. Any other body SHALL be `422` on the field at fault. A name another tag of the project has, ignoring case, SHALL be `409` with `errors.error` `tag_exists` and that tag's `name` and `color`, creating nothing. A create SHALL be decided in this order: `403` for a `pk_` key, `422` on the body, `tag_exists`, then `tag_limit`. The body SHALL follow the strict-JSON rules of change request routes: a body over 64 KiB returns `413`, a non-JSON Content-Type or a Content-Encoding other than `identity` returns `415`, and malformed JSON returns `400`.

### Requirement: Tags are listed, renamed, recolored and deleted
Refs: D7, D17, D18, D19, D21, D30, D39, A3
`GET /api/v1/projects/:project/tags` SHALL list every tag of the project with `name` and `color`, ordered by name ignoring case, for `sk_` and `pk_` keys. `PATCH /api/v1/projects/:project/tags/:name` SHALL take one or both of `name` and `color`, under the rules of creation, and change that tag, answering `200` with its `name` and `color`; every change linked to it SHALL then read the new name and color. A PATCH that changes nothing SHALL answer `200` and record nothing. Renaming to a name another tag of the project has, ignoring case, SHALL be `409` `tag_exists`, changing nothing. `DELETE /api/v1/projects/:project/tags/:name` SHALL remove the tag from every change and delete it, answering `204`. `:name` SHALL be the tag's name percent-encoded, matched ignoring case; a name the project has no tag for SHALL be `404`. A `pk_` create, edit or delete SHALL be `403`. A PATCH SHALL be decided in this order: `403` for a `pk_` key, `404` for a name the project has no tag for, `422` on the body, then `409` `tag_exists`. Deleting a project SHALL delete its tags, and tags SHALL NOT block project deletion.

### Requirement: A project has at most 500 tags
Refs: D15, D17
Creating a tag when the project already has 500 SHALL be `422` with `errors.error` `tag_limit`, creating nothing, and concurrent creates SHALL NOT take a project past 500.

### Requirement: The tag routes are in the OpenAPI document
Refs: D7
Every tag route SHALL be described in the OpenAPI document with its parameters, request body and every response status it returns.
