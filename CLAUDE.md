# TravelMate: Project Context for Claude Code

AI-powered travel planning app. Continue the EXISTING project. Never rebuild from scratch.

## Stack (keep it)
- Mobile: Flutter / Dart / Material 3 (`mobile/`)
- Backend: Python / Flask REST API (`backend/`, port 5000)
- Database: MongoDB Atlas, database `travelmate`
- ML: scikit-learn TF-IDF + cosine similarity, content-based

## Structure
- `backend/app.py`: blueprints: `routes/auth.py`, `recommend.py`, `itinerary.py`, `trips.py`
- `backend/recommender.py`: TF-IDF model (0.85 text sim + 0.15 weighted rating), built at startup
- `backend/itinerary_engine.py`: interest queries, round-robin pick, budget swap, day packing
- `backend/extensions.py`: Mongo `db` and lazy `get_recommender()`
- `backend/auth_utils.py`: JWT (HS256, 7 days) and `@token_required`
- Root scripts: `load_places.py`, `fix_categories.py`, `create_db.py` (data pipeline), `backend/fill_states.py` (Nominatim geocoding to `city_geo_cache.json`)
- Flutter: `mobile/lib/screens/*`, `services/api_service.dart` (generic get/post/delete helpers), `theme.dart`, `config.dart` (base URL)
- `templates/` is a legacy unused Jinja UI. Collections `groups`, `group_members`, `expenses`, `expense_splits` are unused.

## Collections
users, places (~11.2k), trips (user_id, trip_name, dates, destination, people, interests, pace, budget_total), trip_places (trip_id, place_id, day_number, visit_order).

## Existing features (all present in code)
Register, login, JWT, discover/search/filter, ML recommend, itinerary generation, destination autocomplete, interests, pace, entry-fee budget, save itinerary, My Trips, add/remove places, profile, logout.

## Known problems (from audit)
1. SECURITY: `atlas-credentials.env` and `github-psswerd.txt` were committed and pushed. Never print or read secret values. They must be rotated and purged from git history. Make sure they are in `.gitignore`.
2. `app.run(debug=True, host="0.0.0.0")` is unsafe. Make debug controlled by an env var.
3. `SECRET_KEY` is not validated at startup. Fail fast if it is missing.
4. Register does not catch the duplicate-email error (500 instead of 409).
5. `GET /api/trips` and `GET /api/trips/<id>` do not return destination, people, pace or budget_total, which are stored at save time.
6. Data quality: about 97% of places are review-only records with no fee, no visit time and mostly category "General". Some are junk (shops, circles, bridges). No place has lat/lon, only city-level coordinates for some cities. About half have no state.
7. Itinerary groups days by city only. There is no geography or routing. Unknown fees count as 0, which understates cost. Interests like "food" and "spiritual" can match nothing.
8. Recommender loads the full collection including review_text, never refreshes, and takes about 13 s to build.
9. Flutter: token stored in plain SharedPreferences, base URL hardcoded to the emulator, no images, plain theme, no dashboard.
10. Tests: only manual scripts (`test_api.py`, `test_itinerary.py`) with no assertions, and one Flutter widget test. No pytest suite.
11. `fill_states.py` has an invalid contact email in the Nominatim User-Agent.
12. Git shows nearly all files modified. This is CRLF line-ending noise. Add `.gitattributes`. Do not discard real uncommitted work (login/register screens, api_service, geo cache).

## Rules
1. Inspect code before changing it. Reuse existing APIs and services.
2. Do not delete working features. Do not replace working code unnecessarily.
3. Validate all API inputs. Handle external API failures gracefully.
4. All secrets come from environment variables. Never hardcode keys. Never print secrets.
5. No fake or mock API responses presented as completed functionality.
6. Do not claim a feature is complete without testing it. Say what was and was not verified.
7. Keep the DB structure consistent. Avoid unnecessary dependencies.
8. Update documentation (README) when adding features.
9. Mark estimated prices as "estimated" and confirmed prices as "confirmed" in both API and UI.
10. Work phase by phase. Do not start the next phase until the current one is tested and stable.

## Per-phase report
After each phase give: completed features, files created, files modified, endpoints added or changed, DB changes, tests run and results, remaining issues, next phase, one-line git commit message.

## Roadmap
- Phase 0: security cleanup, `.gitattributes`, config hardening (debug flag, SECRET_KEY check), duplicate-email fix, pytest suite for auth/recommender/itinerary
- Phase 1: data foundation: filter low-quality places, geocode places to coordinates, return trip metadata in trips endpoints
- Phase 2: Weather (Open-Meteo, no key) and Smart Budget (attractions, hotel, food, transport, extras, per person and group, estimated vs confirmed, cheaper alternatives)
- Phase 3: Maps and daily routes (distances, travel times, open directions)
- Phase 4: Personalized destination recommendations (rank destinations by interests, budget, duration, people, with reasons)
- Phase 5: Hotels and restaurants (real external data source, budget/cuisine filters, distance from attractions)
- Phase 6: AI packing list generator with interactive checklist
- Phase 7: AI travel chatbot (LLM key in env var, knows current trip context)
- Phase 8: UI/UX polish (home screen, destination images, transitions, loading/empty/error states), then advanced features (voice, multi-language, landmark recognition, preference learning, analytics)

## Decisions (fill in)
- Weather API: Open-Meteo (proposed)
- Maps provider: TODO (Google Maps key vs OpenStreetMap + flutter_map + OSRM)
- Hotel/restaurant data source: TODO
- LLM provider for chatbot: TODO
- Credentials rotated and history purged: TODO
