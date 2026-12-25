# Virtual try-on

A customer picks a photo of themselves and a photo of unstitched fabric. The app shows them in up to three cuts at a time, sewn from that fabric. There are six: Short Kurti, Long Kameez, Anarkali Frock, Shalwar, Straight Trousers and Sharara Suit. The shalwar and the trousers keep the customer's own top. The sharara suit replaces the whole outfit. The endpoints are in [API.md 3.11](API.md#311-virtual-try-on).

**State on 25 December 2026:** built, and tested with the mock image service and a real MongoDB. The real model has made the first three cuts twice, from one photo and one printed fabric, each at the first attempt: with the test command (prompt `v1`) and from the app in the iOS simulator (prompt `v2`). Each took 10 to 12 seconds and cost about $0.042 to $0.045. The person stayed recognisable and the cuts are easy to tell apart. With `v2` the kurti ends at the hip and the frock has a waist seam, gathers and a wider skirt. Still wrong with `v2`: the kameez ends just below the knee instead of mid-calf, the frock ends above the ankles, the print is still smaller on the kurti than on the other two, and the kameez and frock are framed closer than the photo. The kurti also got a small neck slit nobody asked for, and its side slits do not show. Prompt `v3` rewords the kameez hem and the framing. One kameez has been made with it, in 21 seconds for about $0.057: the framing now matches the photo, but the hem still ends just below the knee. The kurti and the frock have not been made with `v3`. Prompt `v4` differs only when a picture of the cut is sent: the hem must end where it does in that picture. One kameez has been made with `v4` and a drawing of a mid-calf kameez, in 12.5 seconds for about $0.047. Its hem is about 40% of the way from knee to ankle, against about 30% with `v3` and a goal of 50%, and nothing of the drawing's look was copied. Prompt `v5` has a drawing for each of these three cuts, which the API sends with every preview, and rules for loose or long clothes, head coverings, borders and embroidered necks. One frock has been made with `v5`, from a second fabric with a border, in 23 seconds for about $0.060. It reaches the ankles, matches the framing of the photo, and has the border once along the hem and at each sleeve end. The skirt is about twice as wide as the waist, not three times, and a row of large flowers above the border was left out. The kameez has not been made with `v5` or later, and the rule for embroidered necks is not tested with a real picture. Prompt `v6` adds the shalwar, the straight trousers and the sharara suit, each with its own drawing. The wording for the first three cuts is the same as in `v5`. One sharara suit has been made with it, from the bordered fabric, in 23 seconds for about $0.060. The two legs are clearly separate, the shoes show, the framing matches the photo, and the border is on both hems and the sleeve ends. The legs are smooth, with few of the deep folds asked for, and the side slits of the kurti do not show. One shalwar has been made with it, from the same fabric, in 22 seconds for about $0.058. The customer's own top stayed, the legs are loose with pleats at the top, and the border is once at each ankle. It is less wide at the hips than the drawing, and the pleats fade out below the thighs. One pair of straight trousers has been made with it, from the same fabric, in 12 seconds for about $0.044. The customer's own top stayed, the legs are straight and end at the ankle, and the border is once at each hem. They have a front seam like a zip fly, which nobody asked for. A harder photo was then tried with the same fabric: another person in a long printed kameez, with a matching dupatta over the head, a hand on the hip and a busy room. The short kurti took 14 seconds and about $0.045, the shalwar 25 seconds and about $0.056. In both, the face, the hands, the dupatta on the head and the room stayed the same, and the fabric did not spread to the furniture. The kurti replaced the long kameez completely. The end of the dupatta that hung over the front was left out, the hem ends lower than asked, around the middle of the thighs, and the hem has the whole decorated end of the cloth instead of one border. The shalwar is fuller and more pleated than the first one, but the kameez above it was shortened from the knees to the thighs, which the prompt forbids, and the small flowers were redrawn larger and in another shape. Prompt `v7` tells the shalwar and the trousers to keep the length of the customer's own top and to copy the motifs as they are. The other four cuts have the same wording as in `v6`. One shalwar has been made with `v7` from the harder photo, in 13 seconds for about $0.047. Both problems are smaller but not gone: the kameez is still shortened, by about half as much as before, and the flowers are smaller and closer to the cloth but not exact. The six `v1` and `v2` pictures were all requested as 3:4 from a 9:16 photo, which probably added to the framing problem. The API now asks for the shape closest to the customer's photo, from 9:16 to 16:9, at the same price per picture. The `v3` kameez was made this way, as 9:16. More people, more fabrics and a physical phone are not tested yet, so finish the [live check](#live-check) first.

## How it works

1. The app sends one request per cut to `POST /api/ai/try-on`, each with its own `Idempotency-Key`, and asks for the status until it is done.
2. The API decodes each photo, turns it upright, shrinks it to 1536 pixels and removes its location and phone details.
3. It saves a `try_ons` record, notes the attempt, and only then calls the image model once.
4. The result is kept for 24 hours in `backend/private/try-on`, which is not served. Only its owner can fetch it.

| Part | Where |
| --- | --- |
| Routes and consent text | `backend/src/modules/try-on/index.js` |
| Limits, duplicates, queue, clean-up | `backend/src/modules/try-on/previews.js` |
| Cuts and prompt | `backend/src/modules/try-on/styles.js` |
| Pictures of a cut, `<style>.jpg`, sent with that cut | `backend/src/modules/try-on/references/` |
| Photo checks | `backend/src/modules/try-on/images.js` |
| Image services | `backend/src/modules/try-on/providers/` |
| App screen | `lib/modules/customer/screens/virtual_tryon_screen.dart` |
| App requests and polling | `lib/modules/customer/services/try_on_service.dart`, `try_on_controller.dart` |

To use another image service, add a file in `providers/` with a `render` method and its cost and choose it in `providers/index.js`. Also add its name in `backend/src/config.js` and a consent text that names it in `index.js`. The app needs no change. The API never switches from one service to another by itself.

This project does not train the image model. It calls a hosted one, and the recommendations match keywords. If the proposal promises TensorFlow or PyTorch training, a Flask service or a React portal, agree the change with the supervisor.

## Settings

All of these go in `backend/.env`. Never commit that file, and never put the key in the app.

| Variable | Default | Meaning |
| --- | --- | --- |
| `SEWSMART_PREVIEW_ENABLED` | `false` | On only when it is exactly `true` |
| `SEWSMART_PREVIEW_PROVIDER` | `gemini` | `gemini` or `mock`. `mock` is refused when `NODE_ENV=production` |
| `GEMINI_API_KEY` | empty | Needed for `gemini` |
| `MONGODB_URI` | see `.env.example` | Needed for `gemini`, so a restart cannot forget what was spent |
| `SEWSMART_IMAGE_MODEL` | `gemini-nano-banana-3` | Image model. One without a price in `providers/gemini.js` is refused |
| `SEWSMART_PREVIEW_TIMEOUT_SECONDS` | `90` | Longest wait for one preview |
| `SEWSMART_PREVIEW_DAILY_LIMIT_PER_USER` | `9` | Previews per customer in 24 hours |
| `SEWSMART_PREVIEW_PROJECT_LIMIT` | `60` | Attempts for the whole project, ever. Failed ones count |
| `SEWSMART_PREVIEW_BUDGET_USD` | `5` | Dollars for the whole project, ever, estimated from Google's token counts |
| `SEWSMART_PREVIEW_CONCURRENCY` | `2` | Previews made at the same time |
| `SEWSMART_PREVIEW_RESULT_HOURS` | `24` | How long a result is kept |
| `SEWSMART_PREVIEW_DIR` | `private/try-on` | Must be outside `UPLOAD_DIR` |
| `SEWSMART_PREVIEW_MOCK_DELAY_MS` | `1500` | Wait of the mock, for showing the progress states |

The project's attempts and dollars are counted in the MongoDB collection `spending`, in one step that several processes can share. `npm run seed` leaves it alone. $0.10 is set aside before each call and replaced by the estimated cost afterwards. When the cost is unknown, for example after a timeout, the $0.10 stays counted. To allow more previews, raise the limits.

## MongoDB on a Mac

A standalone MongoDB is enough: nothing here uses transactions, so no replica set is needed.

```bash
brew install mongodb/brew/mongodb-database-tools mongodb/brew/mongodb-community
brew services run mongodb/brew/mongodb-community
```

`run` starts it until the next restart of the Mac, `start` also starts it at every sign-in. Use `MONGODB_URI=mongodb://127.0.0.1:27017/sewsmart_dev`.

## Run it with the mock

The mock costs nothing and sends nothing to Google. It draws a placeholder marked as a mock, not an AI picture.

```dotenv
SEWSMART_PREVIEW_ENABLED=true
SEWSMART_PREVIEW_PROVIDER=mock
```

Start the API with `npm run dev`, then the app. On a Mac, AirPlay often holds port 5000. If so, set `PORT=5055` and start the app with `--dart-define=API_URL=http://localhost:5055/api` (`http://10.0.2.2:5055/api` on the Android emulator).

## Run it with Gemini

Do this only after the team has agreed to the cost.

1. Create a project in Google AI Studio and turn on billing. Image models have no free tier.
2. Set a budget alert in the Google Cloud console. An alert does not stop spending. The limits above are what stops the API.
3. Create an API key, restrict it to the Generative Language API, and put it in `backend/.env` as `GEMINI_API_KEY`.
4. Set `MONGODB_URI`, `SEWSMART_PREVIEW_PROVIDER=gemini` and `SEWSMART_PREVIEW_ENABLED=true`. For the first run also set `SEWSMART_PREVIEW_PROJECT_LIMIT=3`.
5. Restart the API. The consent text in the app now names Google.

On 25 December 2026 the listed price was $0.0336 for one 1K picture, $1.50 for a million input tokens and $7.50 for a million thinking tokens. Two photos and the prompt are about 2,300 tokens, or $0.0035. The model always thinks: the first three previews used about 1,000 tokens each for it and cost about $0.045 each in all. Check [Google's price list](https://ai.google.dev/gemini-api/docs/pricing) before you start.

Before real customers use it, settle these with [Google's terms](https://ai.google.dev/gemini-api/terms):

- Users must be adults. The app asks them to confirm it, but SewSmart does not check ages.
- The terms speak of professional or business use, not consumer use. Decide whether a student demo and a public app both fit.

### One preview from the command line

`npm run tryon:test` uses the same code, limits and budget as the API, without the app. Put the photos in `backend/private/inputs`, which git ignores.

```bash
npm run tryon:test -- --person private/inputs/persons/person.jpg --fabric private/inputs/fabrics/red-floral.jpg --style short_kurti
```

This is a dry run. It checks everything, shows the prompt and what is left of the limits, and sends nothing. Add `--live` to make one paid attempt. A failure is never repeated, and the same command given again shows the earlier result. `--new-attempt` pays for another one. The drawing of the cut is sent without asking; `--reference <path>` uses another picture instead, and `--out <folder>` changes the folder, inside `backend/private` only.

The picture goes to `private/outputs`, and the model, prompt, time, tokens, estimated cost and size go to `private/reports`. They are not deleted after 24 hours. Delete them yourself.

### Live check

Use photos of a team member who agreed to it. Do not upload them to the free AI Studio playground.

1. Make one Long Kameez preview. Check the face, skin tone, head covering, pose, fabric print and hem.
2. If it is good, make the other two cuts from the same photos and compare them.
3. Try a plain, a printed and a bordered fabric before the demo. Write down the model, the prompt version, the time taken and what went wrong.
4. Read the API log. It must hold no photo, key or customer name.

Only after this may the feature be described as working with AI.

## Deploy and switch off

- Run one API process. The queue and the limits are not shared between processes.
- Serve the API over HTTPS, set `NODE_ENV=production`, and give the server a key of its own.
- Keep `SEWSMART_PREVIEW_DIR` on a disk the web server does not serve.
- Allow uploads of two photos of `MAX_UPLOAD_MB` each in any proxy in front of the API.
- To switch it off, set `SEWSMART_PREVIEW_ENABLED=false` and restart. The app then says previews are off, and the rest keeps working.
- If the key leaks, delete it in AI Studio first, then make a new one.

## Demo

1. Before the audience arrives, start MongoDB, the API and the app, and make one set of previews.
2. Sign in as `ayesha@email.com` with `SEED_USER_PASSWORD`.
3. Open the AI recommendations, search for a style, open a design and tap **Preview on me**. The matching cut is already chosen.
4. Choose the photo of the person and the photo of the fabric, select up to three cuts, and agree to the photo terms.
5. Start. Each cut shows its own progress and appears when it is ready.
6. Show the comparison, then open one preview full screen.
7. Share one with a tailor. Nothing is sent until you confirm, and the original photos are never sent.

With the mock, say that the pictures are placeholders. If the internet fails, show results made earlier with the real model and say when they were made.

## Tests

```bash
cd backend && npm test
flutter test test/try_on_test.dart
```

They never call Google. To add the tests that need MongoDB, name a database they may empty:

```bash
cd backend && MONGODB_TEST_URI=mongodb://127.0.0.1:27017/sewsmart_test npm test
```

They check that several processes never go over the limit, that seeding and restarts do not reset it, and that a server killed halfway does not pay twice.

To run the app's own client against a running API that uses the mock:

```bash
flutter test test/try_on_api_test.dart --dart-define=API_URL=http://localhost:5055/api --dart-define=TRY_ON_PASSWORD=<SEED_USER_PASSWORD>
```

It stops by itself when the API uses a live service.

## Known limits

- A preview is an impression, not a measurement. It does not show fit or exact colour.
- A preview shared in chat stays there after 24 hours. Only the customer and the tailor of that order can open it. Other chat photos and PDFs still have public links that are hard to guess.
- When a call times out or breaks off, the API cannot know whether Google charged for it. It says so, counts the attempt and does not repeat it. The customer decides whether to try again.
- The real size of the cloth is not known, because the photo does not show it. From prompt `v2` on, the width of the fabric photo is taken as twice the customer's shoulder width in every cut. A close-up therefore gives a print that is too small, so photograph about a metre of the cloth, laid flat.
- Every cut is sewn from one fabric. For a three-piece suit, photograph only the piece you want sewn: the shirt piece for a top, the trouser piece for a shalwar. A border is placed along the hem and the sleeve ends, or at the end of each trouser leg. An embroidered neck is placed once at the front, and left out for trousers. Sheer, shiny or heavily embroidered cloth is likely to look less real.
- A top that reaches the ankles is shortened to the knees when only trousers are made, or they could not be seen.
- A hijab or a dupatta on the head is kept. A dupatta on the shoulders is left out, because it hides the garment, but stays when only trousers are made.
- Photos must be JPG, PNG or WebP. HEIC is refused unless the phone converts it when the photo is picked.
