defmodule GoodFlowsWeb.Router do
  @moduledoc "HTTP routes for browser and API clients."
  use GoodFlowsWeb, :router

  import GoodFlowsWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {GoodFlowsWeb.Layouts, :root}
    plug :protect_from_forgery
    # GoodFlowsWeb.Plugs.CSPNonce appends a per-request nonce to script-src.
    plug :put_secure_browser_headers, %{
      "content-security-policy" =>
        "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; media-src 'self'; font-src 'self' data:; connect-src 'self'; frame-ancestors 'self'; base-uri 'self'; form-action 'self'"
    }

    plug GoodFlowsWeb.Plugs.CSPNonce
    plug :fetch_current_scope_for_user
  end

  pipeline :public_pages do
    plug :put_root_layout, html: {GoodFlowsWeb.Layouts, :root}

    plug :put_secure_browser_headers, %{
      "x-frame-options" => "DENY",
      "content-security-policy" =>
        "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' https: data:; frame-ancestors 'none'; base-uri 'none'; object-src 'none'"
    }

    plug GoodFlowsWeb.Plugs.CSPNonce, public: true
  end

  pipeline :api do
    plug :accepts, ["json"]

    plug CORSPlug,
      origin: &GoodFlowsWeb.CORS.origins/0,
      methods: ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
      headers: ["Content-Type", "Authorization", "Accept"],
      max_age: 86_400

    plug OpenApiSpex.Plug.PutApiSpec, module: GoodFlowsWeb.ApiSpec
  end

  # Runs before :api, so an error response is not cached either.
  pipeline :no_store do
    plug :put_no_store
  end

  pipeline :api_authenticated do
    plug GoodFlowsWeb.Plugs.ApiAuth
  end

  # Cache routes are the only routes that accept cache (`ck_`) keys.
  pipeline :api_cache_authenticated do
    plug GoodFlowsWeb.Plugs.ApiAuth, :allow_cache_keys
  end

  # After `:load_project`: refuses `pk_` keys and other projects' `ck_`
  # keys, then responds `503` while no cache bucket is configured.
  pipeline :cache_access do
    plug GoodFlowsWeb.Plugs.RequireCacheAccess
  end

  pipeline :api_write do
    plug GoodFlowsWeb.Plugs.ApiAuth, :require_write_access
    plug GoodFlowsWeb.Plugs.RequireParsedBody
  end

  # Resolves the `:project` path segment; the last plug of a scope, except
  # `:refuse_archived` and `:cache_access`.
  pipeline :load_project do
    plug GoodFlowsWeb.Plugs.LoadProject
  end

  # After `:load_project` and every key, role and cache scope check of the
  # scope: `409 project_archived` for a write to an archived project.
  pipeline :refuse_archived do
    plug GoodFlowsWeb.Plugs.RefuseArchivedProject
  end

  # Authenticates and loads the project for the deployment start route alone,
  # which answers a transient database failure there with a retryable `503`.
  pipeline :deployment_start do
    plug GoodFlowsWeb.Plugs.DeploymentStart
  end

  # Authenticates (private keys only) and loads the project for the read of a
  # run's tests, which answers a transient database failure there with a
  # retryable `503`.
  pipeline :run_tests_read do
    plug GoodFlowsWeb.Plugs.PrivateRead, reads: "tests", unavailable: :run_tests_unavailable
  end

  # The same checks for the read of CI health.
  pipeline :ci_health_read do
    plug GoodFlowsWeb.Plugs.PrivateRead,
      reads: "CI health",
      unavailable: :ci_health_unavailable
  end

  pipeline :load_account do
    plug GoodFlowsWeb.Plugs.LoadAccount
  end

  # Public OAuth endpoints called by MCP clients, some from a browser.
  pipeline :oauth_public do
    plug GoodFlowsWeb.Plugs.OauthBasicCredentials
    plug GoodFlowsWeb.Plugs.OauthCors
  end

  # MCP over Streamable HTTP, one endpoint per account. Not :browser (no
  # cookies or CSRF) and not :api (the same POST may answer JSON or SSE).
  pipeline :mcp do
    plug GoodFlowsWeb.MCP.LoadAccount
  end

  scope "/p/:account", GoodFlowsWeb do
    pipe_through :public_pages

    get "/", PublicController, :account
    get "/:project", PublicController, :project
    get "/:project/releases", PublicController, :releases
    get "/:project/releases.atom", PublicController, :feed
    get "/:project/releases/latest", PublicController, :latest
    get "/:project/releases/latest/files/:name", PublicController, :latest_download
    get "/:project/releases/by-version/latest", PublicController, :legacy_latest
    get "/:project/releases/by-version/latest/files/:name", PublicController, :legacy_download
    get "/:project/releases/:version", PublicController, :release
    get "/:project/releases/:version/files/:name", PublicController, :download
  end

  scope "/", GoodFlowsWeb do
    pipe_through :browser

    get "/", PageController, :home
  end

  # A service webhook's private setup link: no login, so a person or a
  # secure fill can enter the receiver's key. :browser for the CSRF check;
  # the token and key never reach a log (see GoodFlowsWeb.Endpoint).
  scope "/webhook-setup", GoodFlowsWeb do
    pipe_through :browser

    get "/:token", WebhookSetupController, :show, log: false
    post "/:token", WebhookSetupController, :submit, log: false
  end

  ## MCP and its OAuth 2.1 authorization server

  scope "/accounts/:account_slug" do
    pipe_through :mcp

    # Every method goes to one plug: Arbor answers the ones MCP does not use.
    # Not logged: `Parameters:` would hold a presigned URL sent to a tool.
    match :*, "/mcp", GoodFlowsWeb.MCP.AuthPlug, [], log: false
  end

  # OAuth discovery documents (RFC 9728 and RFC 8414). Clients probe several
  # spellings of the authorization-server URL.
  scope "/", GoodFlowsWeb.Oauth do
    pipe_through :oauth_public

    get "/.well-known/oauth-protected-resource/accounts/:account_slug/mcp",
        MetadataController,
        :protected_resource

    get "/.well-known/oauth-authorization-server", MetadataController, :authorization_server

    get "/.well-known/oauth-authorization-server/accounts/:account_slug/mcp",
        MetadataController,
        :authorization_server

    get "/accounts/:account_slug/mcp/.well-known/oauth-authorization-server",
        MetadataController,
        :authorization_server

    options "/.well-known/*path", MetadataController, :options
    options "/accounts/:account_slug/mcp/.well-known/*path", MetadataController, :options
  end

  # OAuth token endpoints. Unauthenticated callers present a code, a refresh
  # token or client credentials, so there is no session and no CSRF check.
  scope "/oauth", GoodFlowsWeb.Oauth do
    pipe_through [:oauth_public, :api]

    post "/register", RegisterController, :register
    post "/token", TokenController, :token
    post "/revoke", RevokeController, :revoke
    post "/introspect", IntrospectController, :introspect
    options "/register", RegisterController, :options
    options "/token", TokenController, :options
  end

  # The authorize endpoint is a browser page for a signed-in user.
  # :require_authenticated_user sends guests to log in and brings them back.
  scope "/oauth", GoodFlowsWeb.Oauth do
    pipe_through [:browser, :require_authenticated_user]

    get "/authorize", AuthorizeController, :authorize
  end

  ## JSON API

  # Spec and docs are public.
  scope "/api/v1" do
    pipe_through :api

    get "/openapi", OpenApiSpex.Plug.RenderSpec, []
    get "/docs", OpenApiSpex.Plug.SwaggerUI, path: "/api/v1/openapi"
    options "/*path", GoodFlowsWeb.Api.V1.PreflightController, :options
  end

  # Public: a tool can ask which server this is even when its key is wrong.
  scope "/api/v1", GoodFlowsWeb.Api.V1, as: :api_v1 do
    pipe_through [:no_store, :api]

    get "/version", VersionController, :show
  end

  # Read endpoints: any valid API key.
  scope "/api/v1", GoodFlowsWeb.Api.V1, as: :api_v1 do
    pipe_through [:api, :api_authenticated]

    get "/me", MeController, :show
    get "/projects", ProjectController, :index
    get "/runs/:id", RunController, :show
    get "/sprites-credential", SpritesCredentialController, :show
  end

  # Project-scoped reads: any valid API key, then the URL's project.
  scope "/api/v1/projects/:project", GoodFlowsWeb.Api.V1, as: :api_v1 do
    pipe_through [:api, :api_authenticated, :load_project]

    get "/", ProjectController, :show
    get "/recipes", RecipeController, :index
    get "/recipes/:id", RecipeController, :show
    get "/recipes/:id/runs", RunController, :index
    # Any valid key. The project is resolved before the action runs.
    get "/workflow-runs", WorkflowRunController, :index
    get "/workflow-runs/:run_id", WorkflowRunController, :show
    get "/review-policy", ReviewPolicyController, :show
    get "/review-policy/versions", ReviewPolicyController, :index
    get "/review-policy/versions/:version", ReviewPolicyController, :show_version
    get "/change-requests", ChangeRequestController, :index
    get "/change-requests/:number", ChangeRequestController, :show
    get "/change-requests/:number/git-facts/:head", ChangeRequestController, :show_git_facts
    get "/change-requests/:number/claims/:head", ChangeRequestController, :show_claims
    get "/change-requests/:number/verdict", ChangeRequestController, :verdict
    get "/change-requests/:number/scenario-sets", ScenarioSetController, :index

    get "/change-requests/:number/scenario-sets/:source/versions/:version",
        ScenarioSetController,
        :show

    get "/change-requests/:number/scenario-sets/:source/compare", ScenarioSetController, :compare
    get "/change-requests/:number/code-reviews", CodeReviewController, :index
    get "/change-requests/:number/code-reviews/:review_id", CodeReviewController, :show
    get "/verify-runs", VerifyRunController, :index
    # Not logged: `Parameters:` would hold a presigned URL sent as a filter.
    get "/verify-runs/:run_id", VerifyRunController, :show, log: false
    get "/feature-index", FeatureIndexController, :show
    get "/feature-index/versions", FeatureIndexController, :index
    get "/feature-index/versions/:version", FeatureIndexController, :show_version
    # Any valid key lists; the change and version reads refuse public keys.
    get "/changes", StoredChangeController, :index
    get "/changes/:change_id", StoredChangeController, :show
    get "/changes/:change_id/versions", StoredChangeController, :versions
    get "/changes/:change_id/versions/:n", StoredChangeController, :show_version
    get "/changes/:change_id/versions/:n/artifacts/*path", StoredChangeController, :artifact
    get "/changes/:change_id/transitions", StoredChangeController, :transitions
    get "/tags", ChangeTagController, :index
    get "/events", EventController, :index
    get "/webhooks", WebhookController, :index
    get "/defects", DefectController, :index
    get "/calibration", CalibrationController, :show
    get "/releases", ReleaseController, :index
    get "/releases/:version", ReleaseController, :show
    get "/releases/:version/files/:name", ReleaseController, :download
    get "/deployments", DeploymentController, :index
    get "/environments", DeploymentController, :environments
    # Private keys only; a public key is refused in the controller.
    get "/specs", SpecsSnapshotController, :show
  end

  # Cache lookup, reserve and commit: `sk_` and `ck_` keys. The per-scope
  # check needs the request's `scope`, so it runs in the controller, and so
  # does the archived project refusal of reserve and commit, after it.
  scope "/api/v1/projects/:project/caches", GoodFlowsWeb.Api.V1, as: :api_v1 do
    pipe_through [:api, :api_cache_authenticated, :load_project, :cache_access]

    get "/entries/:key", CacheEntryController, :show
    get "/entries", CacheEntryController, :lookup
    post "/entries/:key", CacheEntryController, :reserve
    post "/uploads/:upload_id/commit", CacheUploadController, :commit
  end

  # Write endpoints: private (sk_) API keys only.
  scope "/api/v1", GoodFlowsWeb.Api.V1, as: :api_v1 do
    pipe_through [:api, :api_authenticated, :api_write]

    post "/projects", ProjectController, :create
    put "/sprites-credential", SpritesCredentialController, :update
    delete "/sprites-credential", SpritesCredentialController, :delete
  end

  # Project writes an archived project accepts, and those whose owner-or-admin
  # check runs in the controller, which refuses an archived project after it.
  scope "/api/v1/projects/:project", GoodFlowsWeb.Api.V1, as: :api_v1 do
    pipe_through [:api, :api_authenticated, :api_write, :load_project]

    post "/archive", ProjectController, :archive
    post "/unarchive", ProjectController, :unarchive
    patch "/", ProjectController, :update
    delete "/", ProjectController, :delete
    # Owner or admin only, checked before the body is read.
    put "/review-policy", ReviewPolicyController, :update
    delete "/webhooks/:id", WebhookController, :delete
    post "/webhooks/:id/rotate_secret", WebhookController, :rotate_secret
    delete "/cache-keys/:id", CacheKeyController, :delete
  end

  # Project-scoped writes: private (sk_) API keys only, then the URL's
  # project, which must not be archived.
  scope "/api/v1/projects/:project", GoodFlowsWeb.Api.V1, as: :api_v1 do
    pipe_through [:api, :api_authenticated, :api_write, :load_project, :refuse_archived]

    post "/recipes", RecipeController, :create
    put "/recipes/:id", RecipeController, :update
    delete "/recipes/:id", RecipeController, :delete
    post "/recipes/:id/runs", RunController, :create
    post "/test-reports", TestReportController, :create
    # Private keys only. Auth and LoadProject run before WorkflowRunBody.
    post "/workflow-runs", WorkflowRunController, :create
    # Any private key. The number and body are resolved in the controller.
    post "/change-requests", ChangeRequestController, :create
    post "/change-requests/:number/ready", ChangeRequestController, :ready
    post "/change-requests/:number/draft", ChangeRequestController, :draft
    post "/change-requests/:number/close", ChangeRequestController, :close
    post "/change-requests/:number/reopen", ChangeRequestController, :reopen
    post "/change-requests/:number/merged", ChangeRequestController, :merged
    post "/change-requests/:number/git-facts", ChangeRequestController, :report_git_facts
    post "/change-requests/:number/claims", ChangeRequestController, :upload_claims
    post "/change-requests/:number/scenario-sets", ScenarioSetController, :create

    post "/change-requests/:number/scenario-sets/:source/approvals",
         ScenarioSetController,
         :approve

    post "/change-requests/:number/scenario-sets/:source/rejections",
         ScenarioSetController,
         :reject

    get "/change-requests/:number/review", ReviewController, :show

    post "/change-requests/:number/review/items/:item_id/answers",
         ReviewController,
         :answer

    post "/change-requests/:number/review/reapply", ReviewController, :reapply

    get "/change-requests/:number/tasks", ReviewController, :tasks
    post "/change-requests/:number/tasks/:task_id/done", ReviewController, :done

    get "/change-requests/:number/questions", QuestionController, :index
    post "/change-requests/:number/questions", QuestionController, :create

    post "/change-requests/:number/questions/:question_id/answer",
         QuestionController,
         :answer

    get "/change-requests/:number/merge-approval", MergeApprovalController, :show
    post "/change-requests/:number/merge-approval", MergeApprovalController, :create
    post "/change-requests/:number/code-reviews", CodeReviewController, :create

    post "/verify-runs", VerifyRunController, :create
    post "/verify-runs/:run_id/commit", VerifyRunController, :commit
    post "/feature-index", FeatureIndexController, :create
    post "/changes", StoredChangeController, :create
    post "/changes/validate", StoredChangeController, :validate
    post "/changes/:change_id/versions", StoredChangeController, :push
    post "/changes/:change_id/state", StoredChangeController, :move
    patch "/changes/:change_id", StoredChangeController, :update
    post "/changes/pushes/:push_id/commit", StoredChangeController, :commit
    delete "/changes/:change_id", StoredChangeController, :delete
    post "/tags", ChangeTagController, :create
    patch "/tags/:name", ChangeTagController, :update
    delete "/tags/:name", ChangeTagController, :delete
    post "/releases", ReleaseController, :create
    post "/releases/:version/publish", ReleaseController, :publish
    delete "/releases/:version", ReleaseController, :delete
    post "/deployments/:id/status", DeploymentController, :status
    put "/specs", SpecsSnapshotController, :update

    put "/change-requests/:number/parent", ChangeRequestController, :set_parent
    delete "/change-requests/:number/parent", ChangeRequestController, :clear_parent
    put "/change-requests/:number/dependencies", ChangeRequestController, :set_dependencies
    post "/change-requests/:number/retarget", ChangeRequestController, :retarget
    post "/change-requests/:number/merge-lease", MergeLeaseController, :acquire
    post "/merge-leases/:lease_id/heartbeat", MergeLeaseController, :heartbeat
    delete "/merge-leases/:lease_id", MergeLeaseController, :release
    put "/merge-leases/:lease_id/resolution", MergeLeaseController, :resolution
    post "/change-requests/:number/merge-queue", MergeQueueController, :join
    get "/change-requests/:number/merge-queue", MergeQueueController, :show
    delete "/change-requests/:number/merge-queue", MergeQueueController, :leave
    get "/merge-queue", MergeQueueController, :index
    post "/defects", DefectController, :create
    post "/webhooks", WebhookController, :create
  end

  # A run's tests: private keys only, checked in one plug.
  scope "/api/v1/projects/:project", GoodFlowsWeb.Api.V1, as: :api_v1 do
    pipe_through [:api, :run_tests_read]

    get "/workflow-runs/:run_id/tests", WorkflowRunController, :tests
  end

  # A workflow's CI health: private keys only, checked in the same plug.
  scope "/api/v1/projects/:project", GoodFlowsWeb.Api.V1, as: :api_v1 do
    pipe_through [:api, :ci_health_read]

    get "/ci-health", CiHealthController, :show
  end

  # Starting a deployment: the same checks as the writes above, in one plug.
  scope "/api/v1/projects/:project", GoodFlowsWeb.Api.V1, as: :api_v1 do
    pipe_through [:api, :deployment_start]

    post "/deployments", DeploymentController, :create
  end

  # Cache listing and purging: private (sk_) keys only, and `503` while no
  # cache bucket is configured.
  scope "/api/v1/projects/:project", GoodFlowsWeb.Api.V1, as: :api_v1 do
    pipe_through [
      :api,
      :api_authenticated,
      :api_write,
      :load_project,
      :cache_access,
      :refuse_archived
    ]

    get "/caches", CacheEntryController, :index
    delete "/caches/entries/:key", CacheEntryController, :delete
    delete "/caches/entries", CacheEntryController, :delete_matching
  end

  # Cache-key minting and listing: private (sk_) keys only. They work
  # without a cache bucket. Revoking is with the accepted writes above.
  scope "/api/v1/projects/:project", GoodFlowsWeb.Api.V1, as: :api_v1 do
    pipe_through [:api, :api_authenticated, :api_write, :load_project, :refuse_archived]

    get "/cache-keys", CacheKeyController, :index
    post "/cache-keys", CacheKeyController, :create
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:good_flows, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard",
        metrics: GoodFlowsWeb.Telemetry,
        csp_nonce_assign_key: %{script: :csp_nonce, style: :csp_nonce}

      forward "/mailbox", Plug.Swoosh.MailboxPreview,
        csp_nonce_assign_key: %{script: :csp_nonce, style: :csp_nonce}
    end
  end

  ## Account-scoped dashboard

  scope "/dashboard/accounts/:account_slug", GoodFlowsWeb do
    pipe_through [:browser, :require_authenticated_user, :load_account]

    live_session :account_scoped,
      on_mount: [
        {GoodFlowsWeb.UserAuth, :require_authenticated},
        {GoodFlowsWeb.UserAuth, :load_account_context}
      ],
      layout: {GoodFlowsWeb.Layouts, :dashboard} do
      live "/", DashboardLive, :index
      live "/projects", ProjectLive.Index, :index
      live "/projects/:slug", ProjectLive.Show, :show
      live "/projects/:slug/settings", ProjectLive.Settings, :edit
      live "/projects/:slug/runs", WorkflowRunLive.Index, :index
      live "/projects/:slug/runs/:run_id", WorkflowRunLive.Show, :show
      live "/projects/:slug/runs/:run_id/reports/:id", TestReportLive.Show, :show
      live "/projects/:slug/change-requests", ChangeRequestLive.Index, :index
      live "/projects/:slug/change-requests/:number", ChangeRequestLive.Show, :show
      live "/projects/:slug/changes", StoredChangeLive.Index, :index
      live "/projects/:slug/changes/:change_id", StoredChangeLive.Show, :show
      live "/projects/:slug/tags", ChangeTagLive.Index, :index
      live "/projects/:slug/review-policy", ReviewPolicyLive.Show, :show
      live "/projects/:slug/releases", ReleaseLive.Index, :index
      live "/projects/:slug/releases/:version", ReleaseLive.Show, :show
      live "/settings", AccountLive.Settings, :edit
      live "/how-to", HowToLive, :index
      live "/api-keys", ApiKeyLive.Index, :index
      live "/service-accounts", ServiceAccountLive.Index, :index
    end

    get "/projects/:slug/verify-runs/:run_id/artifacts/:artifact_id",
        VerifyRunArtifactController,
        :show

    get "/projects/:slug/releases/:version/files/:name", ReleaseFileController, :show
  end

  scope "/", GoodFlowsWeb do
    pipe_through [:browser, :require_authenticated_user]

    get "/dashboard", DashboardRedirectController, :index
  end

  ## Authentication routes

  scope "/", GoodFlowsWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      on_mount: [{GoodFlowsWeb.UserAuth, :require_authenticated}] do
      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email
      live "/oauth/consent", Oauth.ConsentLive, :show
    end

    post "/users/update-password", UserSessionController, :update_password
  end

  scope "/", GoodFlowsWeb do
    pipe_through [:browser]

    live_session :current_user,
      on_mount: [{GoodFlowsWeb.UserAuth, :mount_current_scope}] do
      live "/users/register", UserLive.Registration, :new
      live "/users/log-in", UserLive.Login, :new
      live "/users/log-in/:token", UserLive.Confirmation, :new
    end

    post "/users/log-in", UserSessionController, :create
    delete "/users/log-out", UserSessionController, :delete
  end

  defp put_no_store(conn, _opts), do: put_resp_header(conn, "cache-control", "no-store")
end
