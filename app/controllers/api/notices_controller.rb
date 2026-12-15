# frozen_string_literal: true

class Api::NoticesController < Api::ApplicationController
  swagger_path "/notices" do
    operation :get do
      key :summary, "Get all Notices"
      key :description, "Returns a list of notices for the authorized user"
      key :tags, ["notice"]
      parameter name: :page, type: :integer, description: "page number", required: false
      parameter name: :per_page, type: :integer, description: "number of elements per page", required: false
      parameter name: :"filter[status]", type: :string, description: "filter by notice status", required: false
      parameter name: :"filter[incomplete]", type: :boolean, description: "show only incomplete notices", required: false
      parameter name: :"filter[tag]", type: :string, description: "filter by a custom notice tag", required: false
      response 200 do
        key :description, "notices response"
        schema do
          key :type, :array
          items { key :$ref, :Notice }
        end
      end
      response :default do
        key :description, "unexpected error"
        schema { key :$ref, :Error }
      end
    end
  end

  def index
    notices = current_user.notices
    filter = params[:filter] || {}
    notices = notices.where(status: filter[:status]) if filter[:status].present?
    notices = notices.incomplete if filter[:incomplete].present?
    notices = notices.tagged_with(filter[:tag], on: :tags) if filter[:tag].present?
    notices = notices.page(params[:page]) if params[:page].present?
    notices = notices.per(params[:per_page]) if params[:per_page].present?
    render json: notices.as_api_response(:public_beta)
  end

  swagger_path "/notices/tags" do
    operation :patch do
      key :summary, "Add or remove tags from Notices"
      key :description, "Adds and removes tags on the specified notices owned by the authorized user"
      key :tags, ["notice"]
      parameter do
        key :name, :body
        key :in, :body
        key :description, "Notice IDs and tags to add or remove"
        key :required, true
        schema do
          key :type, :object
          property :notice_ids do
            key :type, :array
            items { key :type, :integer }
          end
          property :add_tags do
            key :type, :array
            items { key :type, :string }
          end
          property :remove_tags do
            key :type, :array
            items { key :type, :string }
          end
        end
      end
      response 200 do
        key :description, "updated notices"
        schema do
          key :type, :array
          items { key :$ref, :Notice }
        end
      end
      response :default do
        key :description, "unexpected error"
        schema { key :$ref, :Error }
      end
    end
  end

  def tags
    permitted = params.permit(notice_ids: [], add_tags: [], remove_tags: [])
    notice_ids = permitted[:notice_ids]
    add_tags = permitted[:add_tags]
    remove_tags = permitted[:remove_tags]

    notices = current_user.notices.where(id: notice_ids.uniq)

    notices.each do |notice|
      tag_list = notice.tag_list
      tag_list.remove(*remove_tags)
      tag_list.add(*add_tags)
      notice.tag_list = tag_list
      notice.save_incomplete!
    end

    render json: notices.reload.as_api_response(:public_beta)
  end

  swagger_path "/notices" do
    operation :post do
      key :summary, "Create Notice"
      key :description,
          "Creates a new notice, using the signed_id keys from an upload that was created previously as keys to the photos array"
      key :operationId, "addNotice"
      key :tags, ["notice"]
      parameter do
        key :name, :notice
        key :in, :body
        key :description, "Notice to add"
        key :required, true
        schema { key :$ref, :NoticeInput }
      end
      response 201 do
        key :description, "notice response"
        schema { key :$ref, :Notice }
      end
      response :default do
        key :description, "unexpected error"
        schema { key :$ref, :Error }
      end
    end
  end

  def create
    notice = current_user.notices.build(notice_params)
    if notice.save_incomplete!
      render json: notice.as_api_response(:public_beta), status: :created
    else
      render json: notice.errors, status: :unprocessable_entity
    end
  end

  swagger_path "/notices/{token}" do
    operation :get do
      key :summary, "Get Notice"
      key :description, "Gets a notice for the authorized user"
      key :tags, ["notice"]
      parameter do
        key :name, :token
        key :in, :path
        key :description, "Token of notice"
        key :required, true
        key :type, :string
      end
      response 200 do
        key :description, "notice response"
        schema { key :$ref, :Notice }
      end
      response :default do
        key :description, "unexpected error"
        schema { key :$ref, :Error }
      end
    end
  end

  def show
    render json: current_user.notices.from_param(params[:id]).as_api_response(:public_beta)
  end

  swagger_path "/notices/{token}" do
    operation :patch do
      key :summary, "Update Notice"
      key :description,
          "Updates an open notice for the authorized user, including incomplete drafts. " \
          "Omitted fields remain unchanged. The notice is saved as incomplete when required submission data is missing or invalid."
      key :tags, ["notice"]
      parameter do
        key :name, :token
        key :in, :path
        key :description, "Token of notice to update"
        key :required, true
        key :type, :string
      end
      parameter do
        key :name, :notice
        key :in, :body
        key :description, "Notice to update"
        key :required, true
        schema { key :$ref, :NoticeInput }
      end
      response 200 do
        key :description, "notice response"
        schema { key :$ref, :Notice }
      end
      response :default do
        key :description, "unexpected error"
        schema { key :$ref, :Error }
      end
    end
  end

  def update
    notice = current_user.notices.open.from_param(params[:id])
    notice.assign_attributes(notice_params)
    notice.save_incomplete!

    render json: notice.as_api_response(:public_beta)
  end

  swagger_path "/notices/{token}/analyze" do
    operation :patch do
      key :summary, "Start the Analysis of a Notice"
      key :description, "Starts the analysis of a notice for the authorized user"
      key :tags, ["notice"]
      parameter do
        key :name, :token
        key :in, :path
        key :description, "Token of notice to update"
        key :required, true
        key :type, :string
      end
      response 200 do
        key :description, "notice response"
        schema { key :$ref, :Notice }
      end
      response :default do
        key :description, "unexpected error"
        schema { key :$ref, :Error }
      end
    end
  end

  def analyze
    notice = current_user.notices.from_param(params[:id])
    notice.analyze! if notice.open?

    render json: notice.as_api_response(:public_beta)
  end

  swagger_path "/notices/{token}" do
    operation :delete do
      key :summary, "Delete Notice"
      key :description, "Deletes a single notice for the authorized user"
      key :tags, ["notice"]
      parameter do
        key :name, :token
        key :in, :path
        key :description, "Token of notice to delete"
        key :required, true
        key :type, :string
      end
      response 200 do
        key :description, "notice response"
        schema { key :$ref, :Notice }
      end
      response :default do
        key :description, "unexpected error"
        schema { key :$ref, :Error }
      end
    end
  end

  def destroy
    notice = current_user.notices.from_param(params[:id])

    notice.destroy!
    head(200)
  end

  swagger_path "/notices/{token}/photos/{photo_id}" do
    operation :delete do
      key :summary, "Delete Notice Photo"
      key :description,
          "Removes one photo from the authorized user's active, open, unsent notice and returns the updated notice. " \
          "Use the photo's id from a notice response, not a blob ID or upload signed_id. " \
          "Removing the last photo is allowed and makes the notice incomplete. " \
          "Other notices using the same uploaded file keep their photos. " \
          "A repeated deletion returns 404; fetch the notice again to reconcile its photos after an uncertain response."
      key :tags, ["notice"]
      parameter do
        key :name, :token
        key :in, :path
        key :description, "Token of notice"
        key :required, true
        key :type, :string
      end
      parameter do
        key :name, :photo_id
        key :in, :path
        key :description, "Attachment ID from this notice's photos array"
        key :required, true
        key :type, :integer
        key :format, :int64
      end
      response 200 do
        key :description, "updated notice response"
        schema { key :$ref, :Notice }
      end
      response 404 do
        key :description, "Notice or photo not found, or notice is not editable"
        schema { key :$ref, :Error }
      end
      response :default do
        key :description, "unexpected error"
        schema { key :$ref, :Error }
      end
    end
  end

  def destroy_photo
    notice = current_user.notices.active.from_param(params[:id])
    photo = notice.photos.find(params[:photo_id])
    photo.purge_later
    notice.save_incomplete!

    render json: notice.reload.as_api_response(:public_beta)
  end

  swagger_path "/notices/{token}/mail" do
    operation :patch do
      key :summary, "Submit Notice"
      key :description, "Submits a single notice for the authorized user"
      key :tags, ["notice"]
      parameter do
        key :name, :token
        key :in, :path
        key :description, "Token of notice to submit"
        key :required, true
        key :type, :string
      end
      response 200 do
        key :description, "notice response"
        schema { key :$ref, :Notice }
      end
      response :default do
        key :description, "unexpected error"
        schema { key :$ref, :Error }
      end
    end
  end

  def mail
    notice = current_user.notices.from_param(params[:id])

    NoticeMailer.charge(notice, to: notice.selected_email).deliver_later
    notice.mark_shared!

    render json: notice.as_api_response(:public_beta)
  end

  private

  def notice_params
    permitted = params.require(:notice).permit(
      :tbnr,
      :start_date,
      :end_date,
      :registration,
      :brand,
      :color,
      :street,
      :zip,
      :city,
      :location,
      :latitude,
      :longitude,
      :note,
      :tag_list,
      :vehicle_empty,
      :hazard_lights,
      :expired_tuv,
      :expired_eco,
      :over_2_8_tons,
      tags: [],
      photos: [],
    )
    permitted[:tag_list] = permitted.delete(:tags) if permitted.key?(:tags)
    if permitted.key?(:tag_list)
      permitted[:tag_list] = Array(permitted[:tag_list]).flat_map { |tag| tag.to_s.split(/[,;|]/) }.map(&:strip).reject(&:blank?)
    end
    permitted
  end
end
