Rails.application.routes.draw do
  resource :session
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
