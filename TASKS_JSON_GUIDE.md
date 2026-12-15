# Grind Tracker: how to write tasks as JSON for import

This guide is for an assistant that plans work for me. Follow it exactly, and the JSON you give me will import into my Grind Tracker app on the first try.

I import it in the app under **Settings > Tasks JSON > Import**: I paste the JSON (or open a `.json` file), press **Preview**, check the list of changes, and press **Import**.

## The short version

- Reply with **one JSON object**, in a single ```json code block, with nothing else inside the block. No comments and no trailing commas, because it must be strict JSON.
- It always has `"schema": 1`, plus a `"milestones"` list and/or a `"tasks"` list.
- Each milestone and each task has an `id`. **The id is how the app matches things.** The same id updates the existing item. A new id adds a new item.
- When you change existing items, include only the id and the fields you change. Fields you leave out are kept as they are.
- If any part of the JSON is wrong, **nothing** is imported, and the app lists every error. So check the rules below before you answer.

## Top-level shape

```json
{
  "schema": 1,
  "milestones": [ ... ],
  "tasks": [ ... ]
}
```

| Key | Required | Meaning |
|---|---|---|
| `schema` | yes | Must be the number `1`. |
| `milestones` | no | List of milestone objects. Leave it out, or use `[]`, if none change. |
| `tasks` | no | List of task objects. Leave it out, or use `[]`, if none change. |
| `exportedAt`, `summary` | no | Written by the app's export. Accepted and ignored on import. Don't write them yourself. |

Any other top-level key is an error.

## Milestones

A milestone is a group of tasks, like a chapter of the plan.

| Field | Type | Rules |
|---|---|---|
| `id` | text | Required, not empty, unique in the list. |
| `title` | text | Required when the milestone is new. |
| `order` | whole number | Optional. Its position in the list (lower comes first). A new milestone without it goes last. |
| `delete` | `true` | Optional. Deletes the milestone (see "Deleting" below). |

Any other field on a milestone is an error.

## Tasks

| Field | Type | Rules |
|---|---|---|
| `id` | text | Required, not empty, unique in the list. |
| `milestone` | text | Required when the task is new. The `id` of a milestone that already exists in the app, or that the same JSON adds. |
| `title` | text | Required when the task is new, and not empty. Short and specific. |
| `order` | whole number | Optional. Its position inside its milestone (lower comes first). A new task without it goes last in its milestone. |
| `description` | text | Optional. What to do. Defaults to `""`. |
| `doneWhen` | text | Optional. How I know it's finished, as a checkable outcome. Defaults to `""`. |
| `estimateHours` | number or `null` | Optional. Hours, 0 or more; decimals are fine (`1.5`). `null` means no estimate. |
| `plannedDate` | `"yyyy-mm-dd"` or `null` | Optional. A real date, like `"2026-12-17"`. `null` means not planned. |
| `status` | `"todo"`, `"doing"` or `"done"` | Optional. A new task defaults to `"todo"`. |
| `notes` | text | Optional. Defaults to `""`. |
| `forceStatus` | `true` or `false` | Optional. Only needed to change the status of a task that is already done (see below). |
| `delete` | `true` | Optional. Deletes the task. |
| `doneAt`, `hoursSpent` | any | Written by the export. Accepted and ignored. The app works these out itself. |

Any other field on a task is an error.

Text fields (`milestone`, `title`, `description`, `doneWhen`, `notes`) must be strings. Don't use `null` for them: use `""` to clear one.

## Adding, updating and deleting

**Add**: use an id that doesn't exist yet, and give at least the required fields (`title` for a milestone; `title` and `milestone` for a task).

**Update**: use an existing id, and give only the fields that change. For example, this moves one task to Friday and changes nothing else:

```json
{ "schema": 1, "tasks": [ { "id": "write-readme", "plannedDate": "2026-12-18" } ] }
```

To move a task to another milestone, set its `milestone` to the other milestone's id.

**Delete**: an entry with only `id` and `"delete": true`. Nothing else may be in that entry.

```json
{ "schema": 1, "tasks": [ { "id": "old-task", "delete": true } ] }
```

- Deleting an id the app doesn't have is skipped, not an error.
- A milestone can only be deleted if no tasks are left in it. Delete or move its tasks in the same JSON.

**Done tasks are protected.** If a task is already done in the app, the import won't change its status, and the preview says so. Everything else about it can still be updated. To really reopen it, add `"forceStatus": true` next to the new status. Only do that when I ask.

## Choosing ids

- Use short, readable, stable ids in lowercase with hyphens, like `m-backend` or `api-auth`.
- Never reuse an id for something different, because the same id updates the old item.
- When you plan more work later, keep the ids you used before, so your JSON updates my tasks instead of duplicating them.
- If I give you an export from the app, use the ids exactly as they appear there. Tasks I made in the app have ids generated by the app; keep those as they are.

## Working from my export

In the app I can press **Settings > Tasks JSON > Copy export** and paste it to you. It has the same shape as above, with all my milestones and tasks, plus:

- each task's `doneAt` (the day it was finished) and `hoursSpent` (hours I actually logged on it), and
- a `summary` of my last 14 days: minutes worked per day, the daily goal, each day's state, my streak, any debt and my net balance.

Use it to see what's done, what's left and how fast I really work. Then answer with only the changes: new tasks, and updated fields on existing ones. You may also send back an edited copy of the whole export, because `exportedAt`, `summary`, `doneAt` and `hoursSpent` are ignored, but a short JSON with only the changes is easier for me to check in the preview.

## Checklist before you answer

1. `"schema": 1` is there.
2. It's strict JSON: double quotes, no comments, no trailing commas.
3. Every id is unique within its list.
4. Every new task has a `title` and a `milestone` that exists in the app or in this JSON.
5. Every new milestone has a `title`.
6. `order` values are whole numbers, `estimateHours` is a number of 0 or more, and `plannedDate` is a real date written `yyyy-mm-dd`.
7. `status` is only `"todo"`, `"doing"` or `"done"`.
8. Delete entries have only `id` and `"delete": true`, and no milestone is deleted while it still has tasks.
9. No other fields anywhere.

## Full example

This adds one milestone with three tasks, updates a task that already exists, and deletes another:

```json
{
  "schema": 1,
  "milestones": [
    { "id": "m-backend", "title": "Backend API", "order": 2 }
  ],
  "tasks": [
    {
      "id": "api-schema",
      "milestone": "m-backend",
      "order": 1,
      "title": "Design the database schema",
      "description": "Tables for users, posts and comments, with the keys between them.",
      "doneWhen": "A schema file is in the repo and migrates cleanly on an empty database.",
      "estimateHours": 2,
      "plannedDate": "2026-12-16",
      "status": "todo",
      "notes": ""
    },
    {
      "id": "api-auth",
      "milestone": "m-backend",
      "order": 2,
      "title": "Sign-up and log-in endpoints",
      "description": "Email and password, with hashed passwords and a session token.",
      "doneWhen": "Tests cover sign-up, log-in, a wrong password and an expired token, and they pass.",
      "estimateHours": 3.5,
      "plannedDate": "2026-12-17"
    },
    {
      "id": "api-posts",
      "milestone": "m-backend",
      "order": 3,
      "title": "CRUD endpoints for posts",
      "estimateHours": 4,
      "plannedDate": null
    },
    { "id": "write-readme", "plannedDate": "2026-12-19", "estimateHours": 1 },
    { "id": "old-spike", "delete": true }
  ]
}
```

In this example, `write-readme` and `old-spike` are ids that already exist in the app. If they don't, the app reports that `write-readme` is a new task without a title or milestone (an error), and it skips `old-spike` because there's nothing to delete.
