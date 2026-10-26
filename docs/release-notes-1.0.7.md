# FindiPro 1.0.7 (25)

Google Play release notes:

```text
Fixed service provider creation from the admin dashboard.
New providers appear automatically for clients in their service area.
Clients can message providers and request services from their profiles.
Added secure email password setup for admin-created provider accounts.
Improved provider location details and creation error messages.
```

Backend: deployed `admin-create-provider` and updated only provider provisioning
and invitation SQL. Firebase sends a standard password-setup email when branded
Resend delivery is not configured. This release does not activate unrelated
staged marketplace/security migrations.

Validation: provider creation/SQL/endpoint and invitation transport tests;
Flutter admin creation and discovery tests; Android release APK/AAB build.
Live endpoint rejects unauthenticated requests. Production verification found
the existing Firebase service-account secret is invalid JSON; replace it before
retrying the reserved creation request. A real completed admin submission and
recipient inbox check remain necessary for end-to-end production verification.

Follow-up: version 1.0.8 configured the corrected credential with user approval
and recovered both pending accounts on 26 October 2026. See
`docs/release-notes-1.0.8.md` for the completed rollout and validation.
