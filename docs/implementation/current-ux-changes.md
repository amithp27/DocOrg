# Current UI and workflow change coverage

12 November 2026. Initially source/web-only; the user subsequently authorized phone testing, so an updated input-pilot APK was built and installed without clearing data. This checklist maps the latest requested changes to implementation and evidence, rather than treating historical test results as acceptance of new code.

| Request | Implementation / verification boundary |
| --- | --- |
| Download and Share work; Share lists phone apps | Input-pilot native destination picker and ACTION_SEND chooser wired after verified copy/readback. S24 generated PNG saved through Select, Downloaded to a unique filename with exact SHA256 equality, and Share opened Android’s app chooser (cancelled without sending). Recipient read-through remains unvalidated. Browser explicitly simulates both. |
| Document Edit changes tagged members | One encrypted catalog publication changes name and owner IDs; personal IDs require one owner, shared documents allow several. Widget regression preserves payload/document IDs. |
| Trips sorted with documents | Single creation-date ordering, stable identity tie-breaker, newest/oldest options; folders participate too. |
| Local profile default | First use opens the local profile until a name is saved; later entries open the wallet. User opens local account; optional Google/Apple sign-in stays available separately, with Skip. Real providers remain unconfigured. |
| Family only after saved account | Full name must be saved before the family section appears; explanation describes linking documents. |
| Remove birth date/address | Inputs removed; existing encrypted historical fields are preserved rather than silently erased. |
| Quiet empty Traveller IDs and contextual information | Empty ID section has no empty-message string. Info explains only Aadhar, PAN, driving licence and passport appear; other files remain in the collection. |
| User/family photo selection and selfie capture | Shared Select/Capture source path; camera front/back switch; bounded crop/PNG stored as encrypted custom document. Physical camera validation remains pending. |
| Small face with name below | Reused person component in profile, tagging, owner edits, traveller/member selection, folders and member search. Default face48dp, profile hero64dp, micro-caption10pt. |
| Missing photo uses initial | First complete Unicode initial in app gold-on-dark colors. Unreadable image falls back without blocking selection. |
| Universal search | Document name/type, member names and trip/folder names; Trips/Documents/Members scopes. Selecting a member limits to that member’s documents. |
| Small scope symbols beneath search | One fluid row: icon-only Sort plus compact Trips/Documents/Members. No Everyone control on home. No member selected means all members’ documents; Reset clears a member filter. |
| Remove Lock and disable repeated workflow locking | Initial native authentication retained. New composition disables manual Lock, background/screen-off workflow revocation, repeated View/export authentication and viewer timeout. Error/revocation/disposal cleanup remains. Initial updated phone APK already uses this policy. |
| Custom Folder workflow | Document → Folder, named document-link collection with member tags and no Traveller IDs. No extra header action. Version2 collection registry; older binaries fail closed. |
| Keep only Trip/Document/User header actions | Preserved; Folder is inside Document. |
| Thorough tests and localhost first | Final342appPASS/1capture opt-inSKIP, analyzer clean, responsive captures390/411/1280PASS; shared core140/crypto716passing evidence remains applicable. Web refreshed; APK2dad3142… installed and copied to phone Downloads, all hashes match. |

The other standing roadmap items—production paging/migrations, real OAuth setup, iOS, persistent browser vault, OCR, translations and deferred payment-card images—remain separate work. This slice does not claim those are complete. Managed team dispatch, recurring security-review loops and usage tracking remain off.

Latest correction: remove the duplicate family name beside the portrait; retain the single caption under the face and right-aligned Edit/Remove. Final regression and rendered phone/desktop inspection passed.

Latest trip alignment: saved trip title/Edit/Delete share a centered horizontal row; long title ellipsizes with full tooltip. Outer/nested Traveller IDs use borderless expanded/collapsed shapes to remove the two expansion dividers below the new-trip field.

Latest refinements: search scope renamed **Members** (group icon), separate from **User** profile; Traveller IDs info icon sits directly next to the heading, traveller captions/subtitle use theme gold, and trip/folder Document uses the same + symbol/micro-caption as home. First-use profile gate is enabled by default in the shared wallet, requires a saved nonblank encrypted name, and preserves the wallet during validation failures. Final342app tests, analyzer, captures and builds pass; installed on S24 for user review.
