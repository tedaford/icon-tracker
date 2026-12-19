Rails.application.routes.draw do
  resource :session
  # --- Authentication & accounts ---
  scope "session", as: "session" do
    resource :totp, only: %i[new create], controller: "sessions/totps"
    resource :passkey, only: :create, controller: "sessions/passkeys" do
      post :options
    end
  end

  namespace :account do
    resource :setup, only: :show
    resource :security, only: :show
    resources :passkeys, only: %i[create update destroy] do
      post :options, on: :collection
    end
    resource :password, only: %i[new create destroy]
  end

  resource :invitation_acceptance, only: %i[show create], path: "invitations/accept"
  resources :invitations, only: %i[index new create destroy]

  namespace :admin do
    resource :settings, only: %i[show update]
    resources :users, only: %i[index show update] do
      resource :auth_exception, only: %i[create destroy]
      resource :disablement, only: %i[create destroy]
    end
  end
  # --- end authentication ---
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # --- Public, embed & management ---
  resources :icons, only: %i[index show] do
    resources :testimonies, only: :create
  end

  get "embed/icons/:id", to: "embeds#show", as: :embed_icon
  get "privacy", to: "pages#privacy", as: :privacy

  namespace :manage do
    root "dashboard#show"
    resources :icons, except: :show
    resources :parishes, except: :show
    resources :visits, except: :show
    resources :testimonies, only: :index do
      member do
        patch :approve
        patch :reject
      end
    end
  end
  # --- end public ---

  # Defines the root path route ("/")
  root "icons#index"
end
