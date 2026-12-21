# Privacy policy: Tide and Google Calendar

Tide is the desktop shell in this repository. It can show your Google Calendar in its calendar panel and its menu bar. This page explains what it does with your Google data.

## What Tide reads

When you sign in, Tide asks Google for one permission, read-only access to your calendars (`https://www.googleapis.com/auth/calendar.readonly`). With it, Tide reads:

- the list of your calendars, to find the ones ticked in Google Calendar's sidebar
- events in those calendars from the start of today through the next five weeks: title, start and end, location, description (only to find a video-call link), call link, link to the event, your reply, and whether the event is marked busy

Tide cannot create, change or delete anything in your calendar, and it reads nothing else from your Google account.

## Where it goes

Nowhere but your own computer. Tide runs on your machine and talks only to Google's sign-in and Calendar servers. There is no Tide server, and no analytics, advertising or tracking. Your calendar data is not sold, shared or sent to anyone. Nobody, including the author, can see it.

## What Tide stores

All of it is kept in your home folder, readable by your user account only:

- `~/.local/share/tide/google/client.json`: the OAuth client you created in Google Cloud
- `~/.local/share/tide/google/token.json`: your sign-in (a refresh token and a short-lived access token)
- `~/.cache/tide/google.json`: your events, replaced each minute when they're refreshed

## Removing access

- Sign out on the computer: `~/.config/quickshell/tide/gcal.py logout` deletes the sign-in and the cached events.
- Revoke Tide's access everywhere at [myaccount.google.com/permissions](https://myaccount.google.com/permissions).
- Delete `~/.local/share/tide/google/` and `~/.cache/tide/google.json` to remove everything.

## Google API Services User Data Policy

Tide's use of information received from Google APIs adheres to the [Google API Services User Data Policy](https://developers.google.com/terms/api-services-user-data-policy), including the Limited Use requirements.

## Changes and questions

Any change to this policy is made in this file, and its history is in the repository. Questions: open an issue at [github.com/cte/arch-tide/issues](https://github.com/cte/arch-tide/issues).

Last updated: December 21, 2026.
