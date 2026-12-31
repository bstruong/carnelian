Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # MCP Streamable HTTP (stateless). Bearer on /mcp; GET /mcp/health is unauthenticated liveness.
  # Tools: Carnelian::Mcp.tools (registered in later slices).
  mount Carnelian::Mcp.rack_app => "/mcp"

  # Solid Queue Mission Control (HTTP Basic; closed without credentials).
  mount MissionControl::Jobs::Engine, at: "/jobs"

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  root "dashboard#index"
  get "today", to: "digests#index", as: :today
  get "process", to: "processing_queue#index", as: :processing_queue
  get "review", to: "needs_review#index", as: :needs_review
  post "review/:id/confirm", to: "needs_review#confirm", as: :confirm_needs_review
  post "review/:id/leave_unlabeled", to: "needs_review#leave_unlabeled", as: :leave_unlabeled_needs_review
  post "review/:id/pick_label", to: "needs_review#pick_label", as: :pick_label_needs_review
  get "accuracy", to: "accuracy_reviews#index", as: :accuracy
  post "accuracy/:id/confirm", to: "accuracy_reviews#confirm", as: :confirm_accuracy
  post "accuracy/:id/pick_label", to: "accuracy_reviews#pick_label", as: :pick_label_accuracy
  delete "accuracy/corrections/:id", to: "accuracy_reviews#destroy", as: :accuracy_correction
  resources :opportunities, only: [ :index, :show ] do
    member do
      get :confirm
      post :export
      post :dismiss
    end
    resources :analyze_chats, only: [ :create ], module: :opportunities
  end
  get "collections/:id", to: "collections#show", as: :collection,
    constraints: { id: /interviews|recruiters|applications|digests|events|security|uncategorized/ }

  resources :email_accounts, only: [ :index, :show, :update ] do
    post :sync, on: :member
    post :retriage_dry_run, on: :member
    post :retriage_apply, on: :member
    post :sync_all, on: :collection
    post :backfill, on: :collection
  end

  resources :triage_records, only: [ :show ] do
    member do
      post :approve
      post :reject
      post :correct
      post :route
      post :done
      post :snooze
      post :reopen
      post :dismiss
    end
  end

  resources :sender_rules, only: [ :index, :create, :update, :destroy ]

  resources :digests, only: [ :index, :show, :create ] do
    member do
      post :restore
      post :quarantine
      post :bulk
    end
  end

  resources :email_messages, only: [ :show ]
  get "email_images/proxy", to: "email_images#show", as: :email_image_proxy
end
