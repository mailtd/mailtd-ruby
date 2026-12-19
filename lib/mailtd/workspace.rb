# frozen_string_literal: true

module MailTd
  # Members, usage and plan information for the authenticated workspace.
  class Workspace < Resource
    def list_teams
      @http.get("/teams")
    end

    def list_members
      @http.get("/team/members")
    end

    def invite_member(email:, role:)
      @http.write(:post, "/team/members", { email:, role: assignable_role(role) })
    end

    def update_member_role(id, role:)
      @http.write(:patch, "/team/members/#{segment(id)}", { role: assignable_role(role) })
    end

    def remove_member(id)
      @http.write(:delete, "/team/members/#{segment(id)}")
    end

    def plan
      @http.get("/billing/plan")
    end

    def stats(days: 30)
      @http.get("/team/stats", params: { days: })
    end

    private

    def assignable_role(role)
      return role.to_s if %w[admin member viewer].include?(role.to_s)

      raise ArgumentError, "Expected admin, member or viewer role"
    end
  end
end
