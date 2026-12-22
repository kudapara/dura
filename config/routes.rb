Rails.application.routes.draw do
  resource :session, only: %i[new create destroy]
  resource :registration, only: %i[new create]
  resources :passwords, param: :token, only: %i[new create edit update]
  resource :magic_link, only: %i[create show]
  # Muchiround Visa (shared Muchiround account, Logto OIDC). See VisaAuthController.
  post "auth/visa" => "visa_auth#start", as: :visa_sign_in
  post "auth/visa/link" => "visa_auth#link", as: :visa_link
  get "auth/visa/callback" => "visa_auth#callback", as: :visa_callback
  # Legal L2 link notices: nothing links until "Link my account" (POST).
  get "auth/visa/confirm" => "visa_auth#confirm", as: :visa_confirm
  post "auth/visa/confirm" => "visa_auth#accept_link"
  delete "auth/visa/confirm" => "visa_auth#decline_link"
  get "auth/visa/welcome" => "visa_auth#welcome", as: :visa_welcome
  post "auth/visa/welcome" => "visa_auth#accept_welcome"
  delete "auth/visa/welcome" => "visa_auth#decline_welcome"
  delete "auth/visa/session" => "visa_auth#destroy", as: :visa_sign_out
  resources :invitations, only: %i[create show], param: :token do
    post :accept, on: :member
  end
  resource :join, only: %i[new create]

  # Mukando: savings groups across households (tmp/BRIEF.md M9, M13, M14).
  # No household is needed: a brand-new Dura user can accept an invite and
  # use her group without ever making a table. Groups load only through the
  # signed-in person's own active membership (Mukando::BaseController).
  namespace :mukando do
    root "groups#index"
    resources :groups, only: %i[new create show] do
      resources :members, only: :index
      resources :invites, only: %i[create destroy]
      # Rules and payout order: the form, then the rules in plain words, then start.
      resource :cycle, only: %i[new create] do
        post :preview
      end
      # The keeper's single Record sheet (M14): what happened, then its form.
      resource :record, only: %i[show create]
      resources :entries, only: [] do
        post :reverse, on: :member
      end
      # Where the money is kept (K3, R28, R30): every place, its balance, archive.
      resources :locations, only: :index do
        post :archive, on: :member
      end
      # Pool loans (R26, R45, C-1): the loan page with L-1 lines and the P2 warning.
      resources :loans, only: %i[index show]
      # Payout order and turn swaps (R39, M6): both members agree.
      resource :rotation, only: :show
      resources :swaps, only: %i[create update]
      # Share-out (F5, R27, M8, M19): preview, write-off, finalise.
      resource :share_out, only: %i[show create] do
        post :write_off
      end
      # Handing the keeper role over (M12): offer, accept/decline, withdraw.
      resource :keeper, only: %i[show create update]
      # Leaving and my records (R53, M12, C-5, C-6).
      resource :membership, only: %i[show destroy] do
        get :export
        get :agreement
      end
    end
    # Waiting for me: every entry across my groups that asks me to confirm.
    resources :confirmations, only: %i[index update]
    # The emailed invite link (C-4/C-5): look, sign up or in, agree, join; or decline.
    get "join/:token" => "joins#show", as: :join
    post "join/:token/continue" => "joins#continue", as: :join_continue
    post "join/:token" => "joins#create"
    delete "join/:token" => "joins#destroy"
  end

  resources :households, only: %i[new create update destroy] do
    post :switch, on: :member
    post :demo, on: :collection
  end
  resource :account, only: %i[show update]
  # Settings > "Close my account" (Legal E-6): see AccountClosuresController.
  resource :account_closure, path: "account/close", only: %i[show create]
  # Written consent (Legal 5.1 to 5.4): see ConsentsController.
  resource :consent, only: %i[show create destroy] do
    get :copy
    patch :ai
  end
  get "settings/agreement" => "consents#edit", as: :agreement
  resource :ai_notice, only: :destroy # Legal 5.6 Q-6
  resource :privacy_notice, only: :destroy # Legal D2: Privacy Notice 1.3, a notice not a block
  # Weekly digest email: one-click unsubscribe (signed token, no sign-in; POST
  # also takes RFC 8058 one-click) and the Settings on/off toggle.
  get "digest/unsubscribe" => "digest_unsubscribes#show", as: :digest_unsubscribe
  post "digest/unsubscribe" => "digest_unsubscribes#create"
  get "notifications/unsubscribe" => "notification_unsubscribes#show", as: :notification_unsubscribe
  post "notifications/unsubscribe" => "notification_unsubscribes#create"
  resource :digest_subscription, only: :update
  # Bill reminders: one-click unsubscribe (signed token, no sign-in; POST also
  # takes RFC 8058 one-click), the Settings controls, the "send me a test"
  # button, push subscriptions for this PWA install, and the snooze link a
  # push notification carries.
  get "bill_reminders/unsubscribe" => "bill_reminder_unsubscribes#show", as: :bill_reminder_unsubscribe
  post "bill_reminders/unsubscribe" => "bill_reminder_unsubscribes#create"
  # The token rides in the query string, never the path: Rails logs the path
  # verbatim, and filter_parameter_logging covers :token in the query.
  get "bill_reminders/snooze" => "bill_reminder_actions#snooze", as: :bill_reminder_snooze
  resource :bill_reminders, only: :update do
    # "as:" because a "test_"-prefixed helper would be collected as a test
    # method by Minitest in mailer tests that include url_helpers.
    post :test, as: :send_test
  end
  resources :push_subscriptions, only: :create
  delete "push_subscriptions" => "push_subscriptions#destroy", as: :push_subscription
  # The inbox (Notifications): every line Dura has told this person. "seen"
  # is a page saying the person saw the toast, which stops the push; "open"
  # marks it read and goes to the thing itself, in its own household.
  resources :notifications, only: :index do
    member do
      post :seen
      get :open
    end
  end
  # Settings > Notifications: the category switches, quiet hours, and this
  # household's level and mute.
  resource :notification_settings, only: :update
  # The private calendar feed (bills as all-day events). The token is the
  # secret: no sign-in, and revoking it in Settings kills every old URL.
  # It is a query parameter, never a path segment: Rails logs the request path
  # verbatim, while filter_parameter_logging covers :token in the query.
  get "calendar/feed.ics" => "calendar_feeds#feed", as: :calendar_feed_file, format: false
  # Settings controls for that feed: amounts on/off, a new URL, revoke.
  resource :calendar_feed, only: :update, controller: "calendar_feeds" do
    post :rotate
    post :revoke
  end
  # Dura news (product announcements, Legal E-8): the same pair.
  get "news/unsubscribe" => "news_unsubscribes#show", as: :news_unsubscribe
  post "news/unsubscribe" => "news_unsubscribes#create"
  resource :news_subscription, only: :update
  # How the table looks to the signed-in user (Settings). Per user, web only.
  resource :table_style, only: :update
  resource :appearance, only: :update
  get "styleguide" => "styleguides#show", as: :styleguide
  resources :devices, only: :destroy do
    delete :others, on: :collection
  end

  # Household-scoped (Current.household). Every controller below loads records
  # through Current.household associations.
  root "tables#show"
  # The navigation hubs (NavigationHelper): what is coming, and what happened.
  get "plan" => "hubs#plan", as: :plan
  get "money" => "hubs#money", as: :money
  # Envelope order, saved as one list (the /arrange page, BRIEF R9-R11).
  resource :arrangement, path: "arrange", only: %i[show update]
  # Named sections of the table; order and membership are saved by the arrangement.
  resources :envelope_groups, only: %i[create update destroy]
  # Record a spend from anywhere (the table's Record spend, the nav's Spend):
  # one sheet that picks the envelope itself. Move still picks the envelope first.
  resources :spends, only: %i[new create]
  get "moves/new" => "envelope_picks#show", as: :new_move, defaults: { kind: "move" }
  resources :envelopes, except: :index do
    resources :spends, only: %i[new create]
    resources :moves, only: %i[new create]
    # Change notes of one currency for another (multi-currency R6).
    resources :exchanges, only: %i[new create]
    resources :cash_counts, only: %i[new create]
    resources :allowances, only: %i[new create]
  end
  # The signed-in user's private pocket (a solo book). Opening it creates it.
  resource :pocket, only: :show
  resources :cash_ins, only: %i[new create]
  # Loans from the piggy (tmp/BRIEF.md N8/N9): the Loans screen, a request,
  # its approval, and the open loan's repay / skip / reschedule / forgive.
  resources :loans, only: %i[index show new create] do
    member do
      post :approve
      post :decline
      post :cancel
      post :skip
    end
    scope module: :loans do
      resources :repayments, only: %i[new create]
      resource :reschedule, only: %i[new create]
      resource :forgiveness, only: %i[new create]
    end
  end
  resource :loan_notice, only: :destroy
  # Paying off debt: debts owed outside Dura (a record, not money) and the
  # payoff plan, which also lists the Dura loans the household or you owe.
  resource :debt_plan, path: "debt", only: %i[show update]
  resources :debts, only: %i[show new create edit update] do
    member do
      post :close
      post :reopen
    end
    scope module: :debts do
      resources :payments, only: %i[new create]
      resource :balance, only: %i[new create]
    end
  end
  # Investments: things the household pays into and keeps (a stand, a car,
  # shares). A payment is a ledger entry out of an envelope; the investment
  # adds them up. charge_types is the household's list of extra costs.
  resources :investments, only: %i[index show new create edit update] do
    member do
      post :archive
      post :reopen
    end
    scope module: :investments do
      resources :payments, only: %i[new create]
    end
  end
  resources :charge_types, path: "costs", only: %i[index create update destroy]
  resources :settlements, only: %i[new create]
  resources :write_offs, only: %i[new create]
  # Bills: what the household has committed to pay, with due dates. A plan,
  # not money: paying one records an ordinary spend (Bills::Pay).
  resources :bills, except: :destroy do
    post :archive, on: :member
    resources :occurrences, only: :update, controller: "bill_occurrences" do
      member do
        get :pay
        post :pay, action: :record_payment, as: :record_payment
        post :skip
        delete :skip, action: :unskip
        get :match
        post :match, action: :link_spend, as: :link_spend
      end
    end
  end
  # Shared shopping lists: a plan, not money. Finishing the shop records an
  # ordinary spend (Groceries::FinishShop -> Ledger::RecordSpend).
  resources :grocery_lists, path: "shopping", except: :destroy do
    member do
      post :archive
      post :clear
    end
    resource :finish, only: %i[new create], module: :grocery_lists
    resources :items, only: %i[edit update destroy create], controller: "grocery_items" do
      member do
        post :claim
        delete :claim, action: :unclaim
        post :tick
        delete :tick, action: :untick
      end
    end
  end
  # What the household buys, item by item (docs/brainstorms/2026-12-20-item-intelligence-requirements.md):
  # the catalogue, what is due, and where to cut. Read from purchase lines;
  # nothing here is money.
  resources :products, path: "buying", only: %i[index show update] do
    collection do
      get :due
      post :due, action: :add_due
      get :cuts
    end
    member do
      post :merge
      post :not_a_bill
    end
    resources :lines, only: %i[edit update], controller: "purchase_lines"
  end
  # Expected income: money the household knows is coming. Also a plan: the
  # cash-in moves the money, and matching it answers "did it arrive?".
  resources :expected_incomes, except: :destroy do
    post :archive, on: :member
    resources :occurrences, only: :update, controller: "expected_income_occurrences" do
      member do
        post :receive
        delete :receive, action: :unreceive
      end
    end
  end
  # The suggested payday split for an amount (JSON). Plain Ruby arithmetic in
  # Planning::Payday; the coach may explain it, it never computes it.
  get "payday_plan" => "payday_plans#show", as: :payday_plan
  resources :entries, only: %i[index show edit update] do
    post :reverse, on: :member
    # "What was this spend?": list what it bought (Catalogue::Itemise).
    resource :items, only: %i[edit update], controller: "entry_items"
    # Add or remove receipt files on a spend (Receipts::EntryFiles).
    resources :receipts, only: %i[create destroy], controller: "entry_receipts"
  end
  resources :receipts, only: :show
  # Receipt scanning: snap or pick a receipt, check the suggested envelopes,
  # confirm. Confirming (update) is the only step that records spends.
  resources :receipt_scans, only: %i[new create show update destroy] do
    member do
      get :image
      post :retry
    end
  end
  resource :receipt_address, only: :create
  # New-member tour: welcome spotlight + "Learn the table" checklist + sticker.
  resource :tour, only: :show do
    post :seen
    post :dismiss
    post :restart
  end
  resource :piggy, only: %i[show edit update] do
    get :feed
  end
  resource :coach, only: :show do
    resources :messages, only: :create, module: :coaches
    # A card of changes the coach drafted: nothing happens until Confirm.
    resources :proposals, only: [], module: :coaches do
      member do
        post :confirm
        post :dismiss
      end
    end
  end
  resource :month_summary, only: :show
  # Achievements ("stamps"): their own quiet page, a one-line hint on the table.
  resource :stamps, only: :show
  # The month or year in review, and the JSON behind its share card.
  resource :recap, only: :show
  get "recap/card" => "recaps#card", as: :card_recap
  resource :export, only: :show
  resource :settings, only: :show
  # Settings is a list of groups; each opens its own page (two panes from 960 px).
  # Account lives at /account (AccountsController) and the agreement at
  # /settings/agreement (ConsentsController#edit), declared above.
  get "settings/:section" => "settings#show", as: :settings_section,
    constraints: { section: /appearance|household|notifications|calendar|privacy|install|help|danger/ }
  resource :count_everything, only: :show, controller: "count_everything"
  resources :memberships, only: %i[index destroy] do
    post :transfer, on: :member
  end
  resource :join_code, only: :create
  resources :funding_sources, only: %i[index create update destroy]
  resources :insights, only: [] do
    post :dismiss, on: :member
  end

  # Active Storage: direct uploads go through an authenticated controller; the
  # disk service (dev/test) serves short-lived signed URLs only. No permanent
  # blob redirect/proxy routes exist (config.active_storage.draw_routes = false).
  post "/uploads" => "direct_uploads#create", as: :direct_uploads
  scope ActiveStorage.routes_prefix do
    get "/disk/:encoded_key/*filename" => "active_storage/disk#show", as: :rails_disk_service
    put "/disk/:encoded_token" => "active_storage/disk#update", as: :update_rails_disk_service
  end

  # Public: the Terms of Use and Privacy Notice (Legal E-1), no sign-in.
  get "terms" => "legal#terms", as: :terms
  get "privacy" => "legal#privacy", as: :privacy
  # Public: help articles and the files search engines and AI assistants read.
  get "guides" => "guides#index", as: :guides
  get "guides/:slug" => "guides#show", as: :guide, constraints: { slug: /[a-z0-9-]+/ }
  # Public developer docs, the agent instructions file and the CLI download.
  get "developers" => "developers#index", as: :developers
  get "developers/agent.md" => "developers#agent", as: :developer_agent_instructions, format: false
  get "developers/:slug" => "developers#show", as: :developer_page, constraints: { slug: /[a-z0-9-]+/ }
  get "cli/dura" => "developers#cli", as: :cli_download, format: false
  get "robots.txt" => "seo#robots", as: :robots, format: false
  get "sitemap.xml" => "seo#sitemap", as: :sitemap, defaults: { format: :xml }
  get "llms.txt" => "seo#llms", as: :llms, format: false

  # API for apps, scripts and AI agents. Docs: docs/api.md. CLI: cli/dura.
  # Token sessions are created here or from the account screen (api_tokens).
  resources :api_tokens, only: :create

  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      resources :tokens, only: %i[index create destroy]
      resource :me, only: :show, controller: "me"
      # Bill reminders are the person's, not a household's: one switch covers
      # every household they belong to. The time of day is read in each
      # household's own zone. Push subscriptions are one PWA install each.
      resource :reminder_settings, only: %i[show update], controller: "reminder_settings" do
        # "as:" because a "test_"-prefixed helper would be collected as a test
        # method by Minitest in mailer tests that include url_helpers.
        post :test, as: :send_test
      end
      resources :push_subscriptions, only: :create
      delete "push_subscriptions" => "push_subscriptions#destroy", as: :push_subscription
      # The inbox and what may reach the person's phone (also the person's
      # own, across every household and savings group).
      resources :notifications, only: :index do
        post :read, on: :collection
      end
      resource :notification_settings, only: %i[show update], controller: "notification_settings"
      # Mukando (savings groups, M15): a group keeps its own book, so these
      # live outside /households.
      scope "mukando", as: "mukando" do
        resources :confirmations, only: :index, controller: "mukando_confirmations" do
          member do
            post :confirm
            post :dispute
          end
        end
        resources :groups, only: %i[index show], controller: "mukando_groups" do
          member do
            get :position
            get :rotation
          end
          resources :entries, only: %i[index show create], controller: "mukando_entries" do
            post :reverse, on: :member
          end
          resources :locations, only: %i[index create], controller: "mukando_locations" do
            post :archive, on: :member
          end
          resources :loans, only: %i[index show], controller: "mukando_loans"
          resources :swaps, only: :create, controller: "mukando_swaps" do
            member do
              post :accept
              post :decline
              post :cancel
            end
          end
          resource :keeper, only: :create, controller: "mukando_keepers" do
            post :accept
            post :decline
          end
          resource :share_out, only: :show, controller: "mukando_share_outs" do
            post :finalise
          end
        end
      end
      resources :households, only: %i[index show] do
        resources :envelopes, only: %i[index show create update destroy] do
          put :order, on: :collection, action: :arrange
        end
        resources :envelope_groups, only: %i[index show create update destroy] do
          put :order, on: :collection, action: :arrange
        end
        resources :funding_sources, only: %i[index create update destroy]
        resources :spends, only: :create
        resources :cash_ins, only: :create
        resources :moves, only: :create
        resources :exchanges, only: :create
        resources :settlements, only: :create
        resources :cash_counts, only: :create
        resources :allowances, only: :create
        resources :loans, only: %i[index show create] do
          member do
            post :approve
            post :decline
            post :cancel
            post :repay
            post :skip
            post :reschedule
            post :forgive
          end
        end
        resources :entries, only: %i[index show update] do
          post :reverse, on: :member
          # What the spend bought (Catalogue::Itemise). Records, not money.
          resource :items, only: %i[show update], controller: "entry_items"
        end
        # Investments: what the household pays into and keeps. A payment is a
        # ledger entry; charge_types is the household's list of extra costs.
        resources :investments, only: %i[index show create update destroy] do
          member do
            post :pay
            post :reopen
          end
        end
        resources :charge_types, only: %i[index create update destroy]
        # What the household buys, item by item: reads over its purchase
        # lines, and the two writes that tidy the catalogue.
        resources :products, only: %i[index show update] do
          collection do
            get :due
            get :cuts
          end
          post :merge, on: :member
        end
        # Debts owed outside Dura (records, not money) and the payoff plan.
        resource :debt_plan, only: %i[show update], controller: "debt_plans"
        resources :debts, only: %i[index show create update destroy] do
          member do
            post :pay
            post :correct
            post :paid_off
            post :reopen
          end
        end
        resources :ious, only: :index
        resource :month_summary, only: :show
        resource :recap, only: :show
        resources :members, only: :index
        # Bills: committed payments with due dates. Paying one records a
        # normal spend from the bill's envelope (the ledger stays the truth).
        resources :bills, only: %i[index show create update destroy] do
          resources :occurrences, only: %i[index update], controller: "bill_occurrences" do
            member do
              post :pay
              post :skip
              delete :skip, action: :unskip
              post :match
            end
          end
        end
        # Shopping lists (a plan, not money). finish records a normal spend.
        resources :grocery_lists, only: %i[index show create update destroy] do
          member do
            post :finish
            post :clear
          end
          resources :items, only: %i[index create update destroy], controller: "grocery_items" do
            member do
              post :claim
              delete :claim, action: :unclaim
              post :tick
              delete :tick, action: :untick
            end
          end
        end
        resources :expected_incomes, only: %i[index show create update destroy] do
          resources :occurrences, only: :index, controller: "expected_income_occurrences" do
            member do
              post :receive
              delete :receive, action: :unreceive
            end
          end
        end
        # The month's plan (expected income vs bills still due) and the
        # suggested payday split. Both are read-only.
        resource :plan, only: :show, controller: "plans"
        get "payday_plan" => "payday_plans#show"
        resources :receipt_scans, only: %i[index show create destroy] do
          post :confirm, on: :member
        end
        # The private calendar feed of bill due dates (one per membership).
        resource :calendar_feed, only: %i[show update], controller: "calendar_feeds" do
          post :rotate
          post :revoke
        end
      end
    end
    match "*path", to: "v1/base#route_not_found", via: :all, format: false
  end

  get "up" => "rails/health#show", as: :rails_health_check
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker
end
