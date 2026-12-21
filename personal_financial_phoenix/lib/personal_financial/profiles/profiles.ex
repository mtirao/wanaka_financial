defmodule PersonalFinancial.Profiles do
  @moduledoc """
  User profile context (`profiles` table, lowercase JSON contract matching
  `ProfileDTO.hs`).
  """
  import Ecto.Query

  alias PersonalFinancial.Profiles.Profile
  alias PersonalFinancial.{Events, Repo, Validation}

  @required_keys ~w(firstname lastname email cellphone phone gender address city)

  def get_profile(user_id) when is_binary(user_id) do
    Repo.get(Profile, user_id)
  end

  def parse_payload(params) when is_map(params) do
    missing_or_invalid =
      Enum.find(@required_keys, fn key ->
        not (Map.has_key?(params, key) and is_binary(params[key]))
      end)

    case missing_or_invalid do
      nil ->
        {:ok,
         %{
           first_name: params["firstname"],
           last_name: params["lastname"],
           email: params["email"],
           cell_phone: params["cellphone"],
           phone: params["phone"],
           gender: params["gender"],
           address: params["address"],
           city: params["city"]
         }}

      bad_key ->
        {:error, :bad_request, "key #{inspect(bad_key)} must be a string"}
    end
  end

  def parse_payload(_), do: {:error, :bad_request, "expected a JSON object"}

  def validate_attrs(attrs) do
    checks = [
      Validation.optional_text("firstname", 200, attrs.first_name),
      Validation.optional_text("lastname", 200, attrs.last_name),
      Validation.optional_text("email", 200, attrs.email),
      Validation.optional_text("cellphone", 200, attrs.cell_phone),
      Validation.optional_text("phone", 200, attrs.phone),
      Validation.optional_text("gender", 200, attrs.gender),
      Validation.optional_text("address", 200, attrs.address),
      Validation.optional_text("city", 200, attrs.city)
    ]

    Validation.run_checks(checks)
  end

  def create_profile(user_id, params) do
    with {:ok, attrs} <- parse_payload(params),
         :ok <- validate_attrs(attrs) do
      changeset =
        %Profile{}
        |> Ecto.Changeset.change(Map.put(attrs, :user_id, user_id))
        |> Ecto.Changeset.unique_constraint(:user_id, name: :profiles_pkey)

      case Repo.insert(changeset) do
        {:ok, _profile} ->
          Events.broadcast(user_id, :profile_changed)
          :ok

        {:error, %Ecto.Changeset{errors: [user_id: _]}} ->
          {:error, 409, "PROFILE_ALREADY_EXISTS", "A profile already exists for this user."}

        {:error, other} ->
          {:error, other}
      end
    end
  end

  def update_profile(user_id, params) do
    with {:ok, attrs} <- parse_payload(params),
         :ok <- validate_attrs(attrs) do
      {count, _} =
        from(p in Profile, where: p.user_id == ^user_id)
        |> Repo.update_all(
          set: [
            first_name: attrs.first_name,
            last_name: attrs.last_name,
            email: attrs.email,
            cell_phone: attrs.cell_phone,
            phone: attrs.phone,
            gender: attrs.gender,
            address: attrs.address,
            city: attrs.city
          ]
        )

      if count == 0 do
        {:error, 404, "PROFILE_NOT_FOUND", "No profile exists for this user."}
      else
        Events.broadcast(user_id, :profile_changed)
        :ok
      end
    end
  end

  def to_dto(%Profile{} = p) do
    %{
      firstname: p.first_name,
      lastname: p.last_name,
      email: p.email,
      cellphone: p.cell_phone,
      phone: p.phone,
      gender: p.gender,
      address: p.address,
      city: p.city
    }
  end
end
