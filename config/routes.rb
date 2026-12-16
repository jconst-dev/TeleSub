Rails.application.routes.draw do
  get "up" => "api/v1/health#live", as: :rails_health_check

  namespace :api do
    namespace :v1 do
      get "health/live", to: "health#live"
      get "health/ready", to: "health#ready"

      scope :auth, controller: :auth do
        get :csrf
        post :login
        get :session, action: :show
        delete :session, action: :logout
        put :password, action: :change_password
        get :sessions
        delete "sessions/:id", action: :revoke_session
      end

      resources :customers, only: %i[index show create update destroy]

      %w[plans packs services].each do |kind|
        resources kind, controller: :catalog, defaults: { kind: }, only: %i[index show create update destroy] do
          member do
            post :archive
            post :restore
            post :prices, action: :publish_price
            post :compositions, action: :publish_composition if kind == "packs"
          end
        end
      end

      resources :discounts, only: %i[index show create update]
      resource :quote, only: :create

      resources :subscriptions, only: %i[index show create] do
        member do
          post :activate
          post :change
          post :cancel
          post :suspend
          post :reactivate
          delete :scheduled_change, action: :discard_scheduled
        end
      end

      resources :invoices, only: %i[index show] do
        get :pdf, on: :member
        post :pay, on: :member
        post :void, on: :member
        post :billing_runs, on: :collection, action: :run_billing
      end

      resources :payments, only: :index do
        post :resolve, on: :member
      end

      resources :notifications, only: :index do
        post :read, on: :member
        post :read_all, on: :collection
      end

      resources :users, only: %i[index show create update]

      scope :admin, controller: :admin do
        get :settings
        put :settings, action: :update_settings
        get :audit_events
        get :failed_jobs
        post "failed_jobs/:id/retry", action: :retry_job
        get :reconciliation
        get :metrics
      end

      get "reports/summary", to: "reports#summary"
      get "reports/export", to: "reports#export"
    end
  end
end
