# Skirmish party server

Passes messages between the phones in a party. The host's phone runs the match;
nothing about a match is kept here. It runs on Cloudflare's free plan.

## Setting it up (once)

1. Make a free account at https://dash.cloudflare.com/sign-up and confirm the email.
2. Install Node from https://nodejs.org (the LTS button) if `node --version` in
   Terminal says it is not found.
3. In Terminal, from the game's folder:

       cd party-server
       npm install
       npx wrangler login
       npx wrangler deploy

   `login` opens a browser page: press Allow. The first deploy may ask you to pick
   a workers.dev name; anything will do.
4. It finishes with an address like `https://skirmish-party.yourname.workers.dev`.
   Open it in a browser: it should say the server is running.
5. Put that address between the quotes in `Loot Wars Shared/App/PartyServer.swift`
   and build the game.

Only run `npx wrangler deploy` again if something in this folder changes.

## When the game changes

If anything sent between phones changes shape (a new field on `Actor` is enough),
raise `PartyRules.version` in `Core/Party/PartyMessages.swift`. Phones on
different numbers are told to update rather than playing a broken match.

## Testing it on this computer

`npm start` in one Terminal window, `npm test` in another.
