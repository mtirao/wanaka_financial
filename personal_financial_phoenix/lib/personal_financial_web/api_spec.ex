defmodule PersonalFinancialWeb.ApiSpec do
  @moduledoc """
  OpenAPI 3.0 specification for Wanaka Personal Financial (Phoenix).
  Served publicly at `GET /api/openapi.json` and expanded across Phases 1–3.
  """
  @behaviour OpenApiSpex.OpenApi

  alias OpenApiSpex.{
    Components,
    Info,
    MediaType,
    OpenApi,
    Operation,
    PathItem,
    Reference,
    RequestBody,
    Response,
    Schema,
    SecurityScheme,
    Server
  }

  @impl true
  def spec do
    %OpenApi{
      servers: [
        %Server{url: "/", description: "Current origin"}
      ],
      info: %Info{
        title: "Wanaka Personal Financial API",
        version: "1.0.0",
        description: "Complete cookie-session personal finance API (100% parity: Auth, Account, Profile, Preferences, Investor Profile, Holdings, Valuations, Expenses, FX, Net Worth, Shopping, Behavioral Nudges, and Equity Insights)."
      },
      components: %Components{
        securitySchemes: %{
          "sessionCookie" => %SecurityScheme{
            type: "apiKey",
            name: "wanaka_session",
            in: "cookie",
            description: "httpOnly session cookie set by POST /api/auth/login"
          }
        },
        schemas: schemas()
      },
      paths: paths()
    }
    |> OpenApiSpex.resolve_schema_modules()
  end

  defp schemas do
    %{
      "ApiError" => %Schema{
        type: :object,
        properties: %{
          errorCode: %Schema{type: :string},
          errorMessage: %Schema{type: :string},
          errorDetails: %Schema{type: :object, nullable: true, additionalProperties: true}
        },
        required: [:errorCode, :errorMessage, :errorDetails]
      },
      "Health" => %Schema{
        type: :object,
        properties: %{status: %Schema{type: :string}},
        required: [:status]
      },
      "AuthConfigDTO" => %Schema{
        type: :object,
        properties: %{
          registrationMode: %Schema{type: :string, enum: ["invite", "open", "closed"]},
          emailVerificationRequired: %Schema{type: :boolean}
        },
        required: [:registrationMode, :emailVerificationRequired]
      },
      "UserDTO" => %Schema{
        type: :object,
        properties: %{
          id: %Schema{type: :string},
          username: %Schema{type: :string},
          emailVerified: %Schema{type: :boolean}
        },
        required: [:id, :username, :emailVerified]
      },
      "UserResponse" => %Schema{
        type: :object,
        properties: %{user: %Reference{"$ref": "#/components/schemas/UserDTO"}},
        required: [:user]
      },
      "LogoutResponse" => %Schema{
        type: :object,
        properties: %{ok: %Schema{type: :boolean}},
        required: [:ok]
      },
      "ProfileDTO" => %Schema{
        type: :object,
        properties: %{
          firstname: %Schema{type: :string},
          lastname: %Schema{type: :string},
          email: %Schema{type: :string},
          cellphone: %Schema{type: :string},
          phone: %Schema{type: :string},
          gender: %Schema{type: :string},
          address: %Schema{type: :string},
          city: %Schema{type: :string}
        },
        required: [:firstname, :lastname, :email, :cellphone, :phone, :gender, :address, :city]
      },
      "Preferences" => %Schema{
        type: :object,
        properties: %{
          baseCurrency: %Schema{type: :string},
          equityAiProvider: %Schema{type: :string, enum: ["anthropic", "gemini", "antigravity"]},
          equityAiModel: %Schema{type: :string, nullable: true}
        },
        required: [:baseCurrency]
      },
      "InvestorProfileDTO" => %Schema{
        type: :object,
        properties: %{
          capacity: %Schema{type: :object},
          tolerance: %Schema{type: :object},
          capacityScore: %Schema{type: :integer},
          toleranceScore: %Schema{type: :integer},
          riskScore: %Schema{type: :integer},
          riskTier: %Schema{type: :string, enum: ["conservative", "moderate", "balanced", "growth", "aggressive"]},
          targetAllocation: %Schema{type: :object},
          createdAt: %Schema{type: :string, format: :"date-time"},
          updatedAt: %Schema{type: :string, format: :"date-time"},
          reviewDueAt: %Schema{type: :string, format: :"date-time"},
          reviewRequired: %Schema{type: :boolean}
        },
        required: [
          :capacity,
          :tolerance,
          :capacityScore,
          :toleranceScore,
          :riskScore,
          :riskTier,
          :targetAllocation,
          :createdAt,
          :updatedAt,
          :reviewDueAt,
          :reviewRequired
        ]
      },
      "AssetDTO" => %Schema{
        type: :object,
        properties: %{
          id: %Schema{type: :string, format: :uuid},
          kind: %Schema{type: :string, enum: ["asset", "liability"]},
          name: %Schema{type: :string},
          category: %Schema{type: :string},
          currency: %Schema{type: :string},
          notes: %Schema{type: :string, nullable: true},
          quantity: %Schema{type: :number, nullable: true},
          createdAt: %Schema{type: :string, format: :"date-time"},
          updatedAt: %Schema{type: :string, format: :"date-time"},
          currentValue: %Schema{type: :number},
          currentValueDate: %Schema{type: :string, format: :date},
          previousValue: %Schema{type: :number, nullable: true}
        },
        required: [:id, :kind, :name, :category, :currency, :createdAt, :updatedAt, :currentValue, :currentValueDate]
      },
      "ValuationDTO" => %Schema{
        type: :object,
        properties: %{
          id: %Schema{type: :string, format: :uuid},
          assetId: %Schema{type: :string, format: :uuid},
          value: %Schema{type: :number},
          valuedAt: %Schema{type: :string, format: :date},
          note: %Schema{type: :string, nullable: true},
          createdAt: %Schema{type: :string, format: :"date-time"}
        },
        required: [:id, :assetId, :value, :valuedAt, :createdAt]
      },
      "ExpenseDTO" => %Schema{
        type: :object,
        properties: %{
          id: %Schema{type: :string, format: :uuid},
          date: %Schema{type: :string, format: :date},
          spentTime: %Schema{type: :string, nullable: true},
          amount: %Schema{type: :number},
          currency: %Schema{type: :string},
          category: %Schema{type: :string},
          description: %Schema{type: :string, nullable: true},
          shoppingListId: %Schema{type: :string, format: :uuid, nullable: true},
          createdAt: %Schema{type: :string, format: :"date-time"},
          updatedAt: %Schema{type: :string, format: :"date-time"}
        },
        required: [:id, :date, :amount, :currency, :category, :createdAt, :updatedAt]
      },
      "FxRates" => %Schema{
        type: :object,
        properties: %{
          base: %Schema{type: :string},
          asOf: %Schema{type: :string, format: :date},
          source: %Schema{type: :string},
          rates: %Schema{type: :object, additionalProperties: %Schema{type: :number}}
        },
        required: [:base, :asOf, :source, :rates]
      },
      "NetWorthSummary" => %Schema{
        type: :object,
        properties: %{
          currency: %Schema{type: :string},
          asOf: %Schema{type: :string, format: :date, nullable: true},
          totalAssets: %Schema{type: :number},
          totalLiabilities: %Schema{type: :number},
          totalExpenses: %Schema{type: :number},
          netWorth: %Schema{type: :number},
          assetCount: %Schema{type: :integer},
          liabilityCount: %Schema{type: :integer},
          expenseCount: %Schema{type: :integer},
          byCategory: %Schema{type: :array, items: %Schema{type: :object}},
          history: %Schema{type: :array, items: %Schema{type: :object}},
          missingRates: %Schema{type: :array, items: %Schema{type: :string}},
          fx: %Schema{type: :object}
        },
        required: [:currency, :totalAssets, :totalLiabilities, :totalExpenses, :netWorth, :assetCount, :liabilityCount, :expenseCount, :byCategory, :history, :missingRates, :fx]
      }
    }
  end

  defp paths do
    auth = [%{"sessionCookie" => []}]

    %{
      "/api/health" => %PathItem{
        get: op("getHealth", "Health check", [], ok_ref("Health"))
      },
      "/api/auth/config" => %PathItem{
        get: op("getAuthConfig", "Public auth registration capabilities", [], ok_ref("AuthConfigDTO"))
      },
      "/api/auth/login" => %PathItem{
        post: op("login", "Sign in with username/email and password", [], ok_ref("UserResponse"), json_body())
      },
      "/api/auth/register" => %PathItem{
        post: op("register", "Self-service registration", [], created_json(), json_body())
      },
      "/api/auth/verify-email" => %PathItem{
        post: op("verifyEmail", "Verify email address using single-use token", [], ok_ref("LogoutResponse"), json_body())
      },
      "/api/auth/resend-verification" => %PathItem{
        post: op("resendVerification", "Resend email verification link", auth, ok_ref("LogoutResponse"))
      },
      "/api/auth/forgot-password" => %PathItem{
        post: op("forgotPassword", "Request password reset email", [], ok_ref("LogoutResponse"), json_body())
      },
      "/api/auth/reset-password" => %PathItem{
        post: op("resetPassword", "Reset password using token", [], ok_ref("LogoutResponse"), json_body())
      },
      "/api/auth/change-password" => %PathItem{
        post: op("changePassword", "Change password and revoke sessions", auth, ok_ref("LogoutResponse"), json_body())
      },
      "/api/auth/logout" => %PathItem{
        post: op("logout", "Sign out current session", [], ok_ref("LogoutResponse"))
      },
      "/api/auth/logout-all" => %PathItem{
        post: op("logoutAll", "Revoke all active sessions", auth, ok_ref("LogoutResponse"))
      },
      "/api/auth/me" => %PathItem{
        get: op("getMe", "Current authenticated user", auth, ok_ref("UserResponse"))
      },
      "/api/account/export" => %PathItem{
        get: op("exportAccount", "Export all user data as JSON", auth, ok_json())
      },
      "/api/account/delete-confirmation" => %PathItem{
        post: op("requestDeleteConfirmation", "Verify password and issue delete confirmation token", auth, ok_json(), json_body())
      },
      "/api/account" => %PathItem{
        delete: op("deleteAccount", "Permanently delete user account and cascade data", auth, ok_ref("LogoutResponse"))
      },
      "/api/profile" => %PathItem{
        get: op("getProfile", "Get signed-in user profile", auth, ok_ref("ProfileDTO")),
        post: op("createProfile", "Create user profile", auth, no_content(), json_body()),
        put: op("updateProfile", "Replace user profile", auth, no_content(), json_body())
      },
      "/api/preferences" => %PathItem{
        get: op("getPreferences", "Get user preferences", auth, ok_ref("Preferences")),
        put: op("putPreferences", "Replace user preferences", auth, ok_ref("Preferences"), json_body()),
        patch: op("patchPreferences", "Patch user preferences", auth, ok_ref("Preferences"), json_body())
      },
      "/api/investor-profile" => %PathItem{
        get: op("getInvestorProfile", "Get investor risk profile", auth, ok_ref("InvestorProfileDTO")),
        put: op("assessInvestorProfile", "Score and upsert investor risk profile", auth, ok_ref("InvestorProfileDTO"), json_body())
      },
      "/api/assets" => %PathItem{
        get: op("listAssets", "List assets and liabilities", auth, ok_array("AssetDTO")),
        post: op("createAsset", "Create an asset or liability with initial valuation", auth, created_ref("AssetDTO"), json_body())
      },
      "/api/assets/{id}" => %PathItem{
        get: op("getAsset", "Get a single asset or liability", auth, ok_ref("AssetDTO")),
        put: op("updateAsset", "Replace mutable asset fields", auth, ok_ref("AssetDTO"), json_body()),
        patch: op("patchAsset", "Partially update asset fields", auth, ok_ref("AssetDTO"), json_body()),
        delete: op("deleteAsset", "Delete an asset or liability and its valuations", auth, no_content())
      },
      "/api/assets/{id}/valuations" => %PathItem{
        get: op("listValuations", "List valuations of an asset or liability", auth, ok_array("ValuationDTO")),
        post: op("createValuation", "Record a new valuation", auth, created_ref("ValuationDTO"), json_body())
      },
      "/api/assets/{id}/valuations/{valuationId}" => %PathItem{
        get: op("getValuation", "Get a single valuation", auth, ok_ref("ValuationDTO")),
        put: op("updateValuation", "Replace a valuation", auth, ok_ref("ValuationDTO"), json_body()),
        patch: op("patchValuation", "Partially update a valuation", auth, ok_ref("ValuationDTO"), json_body()),
        delete: op("deleteValuation", "Delete a valuation (unless it is the last one)", auth, no_content())
      },
      "/api/valuations" => %PathItem{
        get: op("listAllValuations", "List every valuation across all holdings", auth, ok_array("ValuationDTO"))
      },
      "/api/expenses" => %PathItem{
        get: op("listExpenses", "List daily expenses (optional from/to date filters)", auth, ok_array("ExpenseDTO")),
        post: op("createExpense", "Record a daily expense", auth, created_ref("ExpenseDTO"), json_body())
      },
      "/api/expenses/{id}" => %PathItem{
        get: op("getExpense", "Get a single expense", auth, ok_ref("ExpenseDTO")),
        put: op("updateExpense", "Replace an expense", auth, ok_ref("ExpenseDTO"), json_body()),
        patch: op("patchExpense", "Partially update an expense", auth, ok_ref("ExpenseDTO"), json_body()),
        delete: op("deleteExpense", "Delete an expense", auth, no_content())
      },
      "/api/fx/rates" => %PathItem{
        get: op("getFxRates", "Get live exchange rates re-based to ?base=", auth, ok_ref("FxRates"))
      },
      "/api/net-worth" => %PathItem{
        get: op("getNetWorth", "Get net-worth summary and history in ?currency=", auth, ok_ref("NetWorthSummary"))
      },
      "/api/stores" => %PathItem{
        get: op("listStores", "List user stores", auth, ok_json()),
        post: op("createStore", "Create a store", auth, created_json(), json_body())
      },
      "/api/stores/{id}" => %PathItem{
        get: op("getStore", "Get a store", auth, ok_json()),
        put: op("updateStore", "Replace a store", auth, ok_json(), json_body()),
        patch: op("patchStore", "Partially update a store", auth, ok_json(), json_body()),
        delete: op("deleteStore", "Delete an unused store", auth, no_content())
      },
      "/api/products" => %PathItem{
        get: op("listProducts", "List products (optional ?q= filter)", auth, ok_json()),
        post: op("createProduct", "Create a product", auth, created_json(), json_body())
      },
      "/api/products/{id}" => %PathItem{
        get: op("getProduct", "Get a product", auth, ok_json()),
        put: op("updateProduct", "Replace a product", auth, ok_json(), json_body()),
        patch: op("patchProduct", "Partially update a product", auth, ok_json(), json_body()),
        delete: op("deleteProduct", "Delete an unused product", auth, no_content())
      },
      "/api/products/{id}/prices" => %PathItem{
        get: op("getProductPrices", "Cross-store normalized price comparison for a product", auth, ok_json())
      },
      "/api/shopping-lists" => %PathItem{
        get: op("listShoppingLists", "List shopping lists", auth, ok_json()),
        post: op("createShoppingList", "Create a shopping list with optional initial items", auth, created_json(), json_body())
      },
      "/api/shopping-lists/{id}" => %PathItem{
        get: op("getShoppingList", "Get shopping list details", auth, ok_json()),
        put: op("updateShoppingList", "Replace shopping list metadata", auth, ok_json(), json_body()),
        patch: op("patchShoppingList", "Partially update shopping list metadata", auth, ok_json(), json_body()),
        delete: op("deleteShoppingList", "Delete a shopping list (optional ?deleteExpense=true)", auth, no_content())
      },
      "/api/shopping-lists/{id}/complete" => %PathItem{
        post: op("completeShoppingList", "Complete a shopping list and create/sync linked expense", auth, ok_json())
      },
      "/api/shopping-lists/{id}/reopen" => %PathItem{
        post: op("reopenShoppingList", "Reopen a completed shopping list", auth, ok_json())
      },
      "/api/shopping-lists/{id}/duplicate" => %PathItem{
        post: op("duplicateShoppingList", "Duplicate a shopping list and its items into a new open list", auth, created_json())
      },
      "/api/shopping-lists/{id}/share" => %PathItem{
        post: op("shareShoppingList", "Enable or retrieve a public guest share link for a shopping list", auth, ok_json()),
        delete: op("revokeShoppingListShare", "Revoke the public guest share link for a shopping list", auth, no_content())
      },
      "/api/shared/shopping-lists/{token}" => %PathItem{
        get: op("getSharedShoppingList", "View a shared shopping list without authentication", [], ok_json())
      },
      "/api/shared/shopping-lists/{token}/items/{itemId}" => %PathItem{
        patch: op("patchSharedShoppingItem", "Mark a shared shopping list item purchased and/or update its price", [], ok_json(), json_body())
      },
      "/api/shopping-lists/{id}/items" => %PathItem{
        post: op("createShoppingItem", "Add an item to a shopping list", auth, created_json(), json_body())
      },
      "/api/shopping-lists/{id}/items/{itemId}" => %PathItem{
        put: op("updateShoppingItem", "Replace a shopping list item", auth, ok_json(), json_body()),
        patch: op("patchShoppingItem", "Partially update a shopping list item", auth, ok_json(), json_body()),
        delete: op("deleteShoppingItem", "Remove an item from a shopping list", auth, no_content())
      },
      "/api/nudges" => %PathItem{
        get: op("getNudgeDashboard", "Get North Star goal, stats, and recent behavioral nudges", auth, ok_json())
      },
      "/api/nudges/goal" => %PathItem{
        put: op("upsertNudgeGoal", "Create or update North Star savings goal", auth, ok_json(), json_body())
      },
      "/api/nudges/analyze" => %PathItem{
        post: op("analyzeNudges", "Run predictive spending-window analysis", auth, ok_json())
      },
      "/api/nudges/history" => %PathItem{
        get: op("listNudgeHistory", "List logged behavioral nudges", auth, ok_json())
      },
      "/api/nudges/{id}/resolve" => %PathItem{
        post: op("resolveNudge", "Resolve a pending nudge (avoided/spent/dismissed)", auth, ok_json(), json_body())
      },
      "/api/equities/analyze/batch/default" => %PathItem{
        get: op("analyzeDefaultEquities", "Analyze all user equity holdings", auth, ok_json())
      },
      "/api/equities/analyze/{ticker}" => %PathItem{
        get: op("analyzeEquity", "Analyze a single equity ticker", auth, ok_json())
      }
    }
  end

  defp op(id, summary, security, response, body \\ nil) do
    %Operation{
      operationId: id,
      summary: summary,
      security: security,
      requestBody: body,
      responses: Map.put(response, :default, error_response())
    }
  end

  defp json_body do
    %RequestBody{
      required: true,
      content: %{"application/json" => %MediaType{schema: %Schema{type: :object}}}
    }
  end

  defp ok_ref(schema_name) do
    %{
      200 => %Response{
        description: "OK",
        content: %{"application/json" => %MediaType{schema: %Reference{"$ref": "#/components/schemas/#{schema_name}"}}}
      }
    }
  end

  defp ok_array(schema_name) do
    %{
      200 => %Response{
        description: "OK",
        content: %{
          "application/json" => %MediaType{
            schema: %Schema{type: :array, items: %Reference{"$ref": "#/components/schemas/#{schema_name}"}}
          }
        }
      }
    }
  end

  defp created_ref(schema_name) do
    %{
      201 => %Response{
        description: "Created",
        content: %{"application/json" => %MediaType{schema: %Reference{"$ref": "#/components/schemas/#{schema_name}"}}}
      }
    }
  end

  defp ok_json do
    %{200 => %Response{description: "OK", content: %{"application/json" => %MediaType{schema: %Schema{type: :object}}}}}
  end

  defp created_json do
    %{201 => %Response{description: "Created", content: %{"application/json" => %MediaType{schema: %Schema{type: :object}}}}}
  end

  defp no_content do
    %{204 => %Response{description: "No Content"}}
  end

  defp error_response do
    %Response{
      description: "Error",
      content: %{"application/json" => %MediaType{schema: %Reference{"$ref": "#/components/schemas/ApiError"}}}
    }
  end
end
