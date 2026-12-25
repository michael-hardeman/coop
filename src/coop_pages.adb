with Ada.Exceptions;
with Sparrow.Telemetry;
with Sparrow.Templates; use Sparrow.Templates;
with Coop_Accounts;
with Coop_Assistant;
with Coop_Audit;
with Coop_Chat;         use Coop_Chat;
with Coop_Settings;
with Coop_Health;
with Coop_Provider;
with Coop_Secrets;
with Coop_Sites;
with Coop_Units;        use Coop_Units;
with Coop_Updates;

package body Coop_Pages is

   Views : Sparrow.Templates.Library;

   SESSION_KEY : constant Str :=
      Coop_Provider.Read_Key (Sparrow.Environment ("COOP_SESSION_KEY_FILE",
                                                   Default => Coop_Settings.Setting_File ("session.key")));

   VISITORS : constant Store := Cookie_Store (Secret      => (if SESSION_KEY'Length >= 32 then SESSION_KEY else Random_Secret),
                                              Cookie_Name => "coop_session",
                                              Secure      => False,
                                              Same_Site   => Strict);

   SCRATCH : constant Str :=
      Sparrow.Environment ("XDG_RUNTIME_DIR", Default => "/tmp") & "/coop";

   function Idle_Setting return Long is
      Minutes : Long    := 0;
      Valid   : Boolean := False;
      begin
         Sparrow.Parse_Decimal (Sparrow.Environment ("COOP_IDLE_MINUTES", Default => "30"), Minutes, Valid);
         return (if Valid and then Minutes > 0 then Minutes else 30);
      end;

   IDLE_MINUTES : constant Long := Idle_Setting;
   IDLE_LIMIT   : constant Long := IDLE_MINUTES * 60;
   SEEN_STEP    : constant Long := Long'Min (60, IDLE_LIMIT / 10);

   function Polling (Request : Http_Request) return Boolean is (Header (Request, "X-Coop-Poll") = "1");

   function Seen_At (Session : Sparrow.Http.Session) return Long is
      Seen  : Long    := 0;
      Valid : Boolean := False;
      begin
         if Has (Session, "seen") then
            Sparrow.Parse_Decimal (Str (Get (Session, "seen")), Seen, Valid);
         end if;
         return (if Valid then Seen else 0);
      end;

   function Visitor (Request : Http_Request) return Sparrow.Http.Session is
      NOW     : constant Long          := Long (Sparrow.Http.Now (Request));
      Session : Sparrow.Http.Session := Load (VISITORS, Request);
      SEEN    : constant Long          := Seen_At (Session);
      begin
         if SEEN > 0 and then not Polling (Request) and then NOW - SEEN in SEEN_STEP..IDLE_LIMIT then
            Set (Session, "seen", Str_UTF8 (Trim (Image (NOW), Both)));
         end if;
         return Session;
      end;

   procedure Keep (Session : in out Sparrow.Http.Session; Response : in out Http_Response) is
      begin
         Remove_Header (Response, "Set-Cookie");
         Save (VISITORS, Session, Response);
      end;

   procedure Load_Views (Directory : Str) is
      Loaded, Failed : Natural;
      begin
         Sparrow.Templates.Load_Directory (Views, Directory, Loaded, Failed,
                                           Reload => Sparrow.Environment ("COOP_RELOAD_TEMPLATES") = "on");
         if Failed > 0 or else Loaded = 0 then
            raise Program_Error with To_String ("templates in " & Directory & ": " & Image (Failed) & " did not compile");
         end if;
      end;

   ---------------
   -- Rendering --
   ---------------

   procedure Render (Response : in out Http_Response;
                     Session  : in out Sparrow.Http.Session;
                     Name     : Str;
                     Data     : in out Binding_Set;
                     Status   : Status_Code := OK) is
      Found : Boolean := False;
      begin
         Set (Data, "csrf_token", Str_UTF8 (Csrf_Token (Session)));
         Set (Data, "status",     Str_UTF8 (Directory));
         Set (Data, "assistant",  Coop_Assistant.Enabled);
         Set (Data, "model",      Str_UTF8 (Coop_Provider.Model));
         Set (Data, "user_name",  Get (Session, "user_name"));
         if Has (Session, "flash") then
            Set (Data, "flash", Get (Session, "flash"));
            Remove (Session, "flash");
         end if;
         Keep (Session, Response);
         Begin_Content (Response, Status, TEXT_HTML);
         Sparrow.Templates.Render (Views, Name, Sparrow.Templates.Source (Data), Response.Content, Found);
         if not Found then
            raise Program_Error with To_String ("no template " & Name);
         end if;
      end;

   procedure Redirect_With (Response          : in out Http_Response;
                            Session           : in out Sparrow.Http.Session;
                            Location, Message : Str) is
      begin
         if Message'Length > 0 then
            Set (Session, "flash", Str_UTF8 (Message));
         end if;
         Keep (Session, Response);
         Redirect (Response, Location);
      end;

   function Form_Is_Ours (Request  : Http_Request;
                          Response : in out Http_Response;
                          Session  : Sparrow.Http.Session) return Boolean is
      begin
         if Csrf_Valid (Session, Request) then
            return True;
         end if;
         Send (Response, FORBIDDEN, "This form has expired. Go back, reload the page and try again.");
         return False;
      end;

   -------------
   -- Logging --
   -------------

   function Signed_In (Request : Http_Request; Session : in out Sparrow.Http.Session) return Boolean is
      Id    : Long    := 0;
      Valid : Boolean := False;
      begin
         if not Has (Session, "user_id") then
            return False;
         end if;
         Sparrow.Parse_Decimal (Str (Get (Session, "user_id")), Id, Valid);
         Check_Generation (Session, (if Valid then Coop_Accounts.Stamp_Of (Worker (Request), Id) else 0));
         if not Has (Session, "user_id") or else Generation (Session) = 0 then
            return False;
         end if;
         if Long (Sparrow.Http.Now (Request)) - Seen_At (Session) > IDLE_LIMIT then
            Log_Info (Request, "logged off idle", Sparrow.Telemetry.Field ("user", Str (Get (Session, "user_name"))));
            Clear (Session);
            Renew (Session);
            Set (Session, "flash", Str_UTF8 ("You were logged off after " & Image (IDLE_MINUTES) & Str'(if IDLE_MINUTES = 1 then " minute" else " minutes") & " without use."));
            return False;
         end if;
         return True;
      end;

   function Safe_Destination (Path : Str) return Boolean
      is (Path'Length > 1 and then Path (Path'First) = '/' and then Path (Path'First + 1) not in '/' | '\');

   procedure Guard (Action : Handler; Request : Http_Request; Response : in out Http_Response) is
      Session : Sparrow.Http.Session := Visitor (Request);
      QUERY   : constant Str         := Sparrow.Http.Query (Request);
      begin
         if Signed_In (Request, Session) then
            Keep (Session, Response);
            Action (Request, Response);
         elsif Header (Request, "HX-Request") = "true" then
            Keep (Session, Response);
            Set_Header (Response, "HX-Redirect", "/login");
            Send (Response, UNAUTHORIZED, "Log on again.");
         else
            if Verb (Request) = Get then
               Set (Session, "after_login", Str_UTF8 (Path (Request) & (if QUERY'Length > 0 then "?" & QUERY else "")));
            end if;
            Redirect_With (Response, Session, "/login", "");
         end if;
      end;

   package Guarded_Routes is new Object_Routes (Handler, Guard);

   function Signed (Action : not null Handler) return Route_Handler is (Guarded_Routes.Route (Action));

   function Scratch_Of (Request : Http_Request) return Str
      is (SCRATCH & "/check-" & Trim (Image (Integer (Worker (Request))), Both));

   function Lamp_Name (State : Unit_State) return Str_UTF8
      is (case Lamp_Of (State) is
            when Lamp_Off  => "off",
            when Lamp_On   => "on",
            when Lamp_Busy => "busy",
            when Lamp_Bad  => "bad");

   procedure Bind_State (Data : in out Binding_Set; Name : Str; State : Unit_State; Within : Scope := TOP_SCOPE) is
      begin
         Set (Data, "name",      Str_UTF8 (Name),                                        Within);
         Set (Data, "kind",      Str_UTF8 (Extension (Kind_Of (Name))),                  Within);
         Set (Data, "service",   Str_UTF8 (Service_Of (Name)),                           Within);
         Set (Data, "lamp",      Lamp_Name (State),                                      Within);
         Set (Data, "state",     Str_UTF8 (Describe (State)),                            Within);
         Set (Data, "container", Str_UTF8 (if Length (State.Container) = 0 then "none"
                                           else To_Str (State.Status)),                  Within);
         Set (Data, "ports",     Str_UTF8 (if Length (State.Ports) = 0 then "none" else To_Str (State.Ports)), Within);
         Set (Data, "restarts",  Str_UTF8 (To_Str (State.Restarts)),                     Within);
         Set (Data, "since",     Str_UTF8 (if Length (State.Since) = 0 then "never" else To_Str (State.Since)), Within);
         Set (Data, "restarted", To_Str (State.Restarts) /= "" and To_Str (State.Restarts) /= "0", Within);
         Set (Data, "troubled",  Troubled (State),                                       Within);
         Set (Data, "problem",   Str_UTF8 (To_Str (State.Problem)),                      Within);
      end;

   function Site_For (State : Unit_State; Sites : Coop_Sites.Site_List) return Str is
      PORTS : constant Str := To_Str (State.Ports);
      begin
         for Site of Sites loop
            if Index (PORTS, ":" & Trim (Image (Integer (Site.Port)), Both) & "->") > 0 then
               return Coop_Sites.Address_Of (To_Str (Site.Name));
            end if;
         end loop;
         return "";
      end;

   procedure Bind_Site (Data : in out Binding_Set; Address : Str; Within : Scope := TOP_SCOPE) is
      begin
         Set (Data, "linked", Address'Length > 0, Within);
         Set (Data, "site",   Str_UTF8 (Address), Within);
      end;

   function Advice_For (Name : Str) return Coop_Updates.Advice is
      begin
         if Kind_Of (Name) in Container_Unit | Image_Unit then
            return Coop_Updates.Advise (Read (Name));
         end if;
         return (others => <>);
      exception
         when Unit_Error | Use_Error => return (others => <>);
      end;

   procedure Bind_Update (Data : in out Binding_Set; Name : Str; Within : Scope) is
      use Coop_Updates;
      SAID    : constant Advice := Advice_For (Name);
      TRACKED : constant Str    := To_Str (SAID.Tracked);
      LATEST  : constant Str    := To_Str (SAID.Latest);
      VERSION : constant Str    := To_Str (SAID.Version);
      COLON   : constant Natural := Index (TRACKED, ":", Backward);
      TAG     : constant Str    := (if COLON = 0 then TRACKED else TRACKED (COLON + 1..TRACKED'Last));
      SHORT   : constant Str    := (if LATEST'Length >= 19 then LATEST (LATEST'First..LATEST'First + 18) else LATEST);
      begin
         Set (Data, "update",   SAID.Kind = Newer_Image, Within);
         Set (Data, "unpinned", SAID.Kind = Not_Pinned,  Within);
         Set (Data, "update_label",
              Str_UTF8 (if VERSION'Length > 0 and then VERSION /= TAG then "Update: " & VERSION
                        else "Update: " & TAG & " (" & SHORT & ")"), Within);
         Set (Data, "update_title",
              Str_UTF8 (if SAID.Kind = Newer_Image
                        then TRACKED & " now points to " & LATEST & ". Read the release notes, then pin the new "
                             & "digest in Image= and restart the unit."
                        else Str'("Image= names a tag but no @sha256: digest, so the image can change without anyone "
                             & "deciding to update it. Pin it as Image=NAME:TAG@sha256:DIGEST.")), Within);
      end;

   procedure Bind_Units (Data : in out Binding_Set) is
      UNITS : constant Name_List             := Names;
      STATE : constant State_List            := States (UNITS);
      SITES : constant Coop_Sites.Site_List  := Coop_Sites.List;
      Item  : Scope;
      begin
         Set_Empty_List (Data, "units");
         for I in UNITS'Range loop
            Item := Add_Item (Data, "units");
            Bind_State (Data, To_Str (UNITS (I)), STATE (I), Item);
            Bind_Site (Data, Site_For (STATE (I), SITES), Item);
            Bind_Update (Data, To_Str (UNITS (I)), Item);
         end loop;
      end;

   procedure Bind_Units_Safely (Data : in out Binding_Set) is
      begin
         Bind_Units (Data);
      exception
         when Error : others =>
            declare
               REASON : constant Str := To_Str (Ada.Exceptions.Exception_Information (Error));
            begin
               Sparrow.Telemetry.Error ("units could not be listed: " & REASON);
               Set_Empty_List (Data, "units");
               Set (Data, "broken", True);
               Set (Data, "failure", Str_UTF8 (REASON));
            end;
      end;

   procedure Bind_Unit_State (Data : in out Binding_Set; Name : Str) is
      ONE   : constant Name_List  := (1 => To_Str_Unbound (Name));
      STATE : constant State_List := States (ONE);
      begin
         Bind_State (Data, Name, STATE (1));
         Bind_Site (Data, Site_For (STATE (1), Coop_Sites.List));
      end;

   procedure Bind_Logs (Data : in out Binding_Set; Name : Str; Seen : in out Str_Unbound) is
      Output : Buffer;
      begin
         Logs (Name, Output);
         declare
            TEXT : constant Str := Content (Output);
         begin
            Seen := To_Str_Unbound (Trim (Image (Long (Sparrow.Hash (TEXT))), Both));
            Set (Data, "logs", Str_UTF8 (TEXT));
            Set (Data, "seen", Str_UTF8 (To_Str (Seen)));
         end;
         Free (Output);
      end;

   procedure Render_Fragment (Response : in out Http_Response; Name : Str; Data : in out Binding_Set) is
      Found : Boolean := False;
      begin
         Set_Header (Response, "Cache-Control", "no-store");
         Begin_Content (Response, OK, TEXT_HTML);
         Sparrow.Templates.Render (Views, Name, Sparrow.Templates.Source (Data), Response.Content, Found);
         if not Found then
            raise Program_Error with To_String ("no template " & Name);
         end if;
      end;

   procedure Bind_Kinds (Data : in out Binding_Set; Chosen : Str) is
      Item : Scope;
      begin
         for Kind in Unit_Kind loop
            Item := Add_Item (Data, "kinds");
            Set (Data, "value",    Str_UTF8 (Extension (Kind)), Item);
            Set (Data, "selected", Extension (Kind) = Chosen,   Item);
         end loop;
      end;

   procedure Render_Unit (Response : in out Http_Response;
                          Session  : in out Sparrow.Http.Session;
                          Name     : Str;
                          Text     : Str;
                          Status   : Status_Code := OK) is
      Data : Binding_Set;
      Seen : Str_Unbound;
      begin
         Set (Data, "title",   Str_UTF8 (Name));
         Set (Data, "content", Str_UTF8 (Text));
         Bind_Unit_State (Data, Name);
         Bind_Logs (Data, Name, Seen);
         Render (Response, Session, "unit", Data, Status);
      end;

   --------------
   -- Handlers --
   --------------

   procedure Index (Request : Http_Request; Response : in out Http_Response) is
      Session : Sparrow.Http.Session := Visitor (Request);
      Data    : Binding_Set;
      begin
         Set (Data, "title", "Units");
         Set (Data, "images_checked", Str_UTF8 (Coop_Updates.Checked_Ago));
         Bind_Units_Safely (Data);
         Render (Response, Session, "index", Data);
      end;

   procedure Unit_Rows (Request : Http_Request; Response : in out Http_Response) is
      Data : Binding_Set;
      begin
         Bind_Units_Safely (Data);
         Render_Fragment (Response, "rows", Data);
      end;

   procedure Unit_Status (Request : Http_Request; Response : in out Http_Response) is
      NAME : constant Str := Parameter (Request, "name");
      Data : Binding_Set;
      begin
         if not Unit_Exists (NAME) then
            Fail (Response, NOT_FOUND);
            return;
         end if;
         Bind_Unit_State (Data, NAME);
         Render_Fragment (Response, "unit_status", Data);
      end;

   procedure Unit_Logs (Request : Http_Request; Response : in out Http_Response) is
      NAME : constant Str := Parameter (Request, "name");
      Data : Binding_Set;
      Seen : Str_Unbound;
      begin
         if not Unit_Exists (NAME) then
            Fail (Response, NOT_FOUND);
            return;
         end if;
         Set (Data, "name", Str_UTF8 (NAME));
         Bind_Logs (Data, NAME, Seen);
         if To_Str (Seen) = Query_Value (Request, "seen") then
            Set_Header (Response, "Cache-Control", "no-store");
            Send (Response, NO_CONTENT, "");
            return;
         end if;
         Render_Fragment (Response, "unit_logs", Data);
      end;

   procedure New_Unit (Request : Http_Request; Response : in out Http_Response) is
      Session : Sparrow.Http.Session := Visitor (Request);
      Data    : Binding_Set;
      begin
         Set (Data, "title", "New unit");
         Bind_Kinds (Data, Query_Value (Request, "kind"));
         Render (Response, Session, "new", Data);
      end;

   procedure Create (Request : Http_Request; Response : in out Http_Response) is
      Session   : Sparrow.Http.Session := Visitor (Request);
      BASE      : constant Str         := Trim (Form_Value (Request, "name"), Both);
      KIND_NAME : constant Str         := Form_Value (Request, "kind");
      Data      : Binding_Set;
      Output    : Buffer;
      Reloaded  : Boolean              := False;
      begin
         if not Form_Is_Ours (Request, Response, Session) then return; end if;
         for Kind in Unit_Kind loop
            if Extension (Kind) = KIND_NAME and then Valid_Base (BASE) then
               declare
                  FILE_NAME : constant Str := BASE & "." & Extension (Kind);
               begin
                  if Unit_Exists (FILE_NAME) then
                     Set (Session, "flash", Str_UTF8 (FILE_NAME & " already exists."));
                     exit;
                  end if;
                  Write (FILE_NAME, Skeleton (BASE, Kind));
                  Reload (Output, Reloaded);
                  Free (Output);
                  Redirect_With (Response, Session, "/units/" & FILE_NAME,
                                 "Created " & FILE_NAME & ". Edit it, save, then start it.");
                  return;
               end;
            end if;
         end loop;
         if not Has (Session, "flash") then
            Set (Session, "flash", "A name is 1 to 64 letters, digits, '.', '_' or '-', starting with a letter or digit.");
         end if;
         Set (Data, "title", "New unit");
         Set (Data, "name", Str_UTF8 (BASE));
         Bind_Kinds (Data, KIND_NAME);
         Render (Response, Session, "new", Data, UNPROCESSABLE_CONTENT);
      end;

   procedure Show (Request : Http_Request; Response : in out Http_Response) is
      Session : Sparrow.Http.Session := Visitor (Request);
      NAME    : constant Str         := Parameter (Request, "name");
      begin
         if not Unit_Exists (NAME) then
            Fail (Response, NOT_FOUND);
            return;
         end if;
         Render_Unit (Response, Session, NAME, Read (NAME));
      end;

   procedure Save (Request : Http_Request; Response : in out Http_Response) is
      Session  : Sparrow.Http.Session := Visitor (Request);
      NAME     : constant Str         := Parameter (Request, "name");
      TEXT     : constant Str         := Normalize (Form_Value (Request, "content"));
      Output   : Buffer;
      Valid    : Boolean              := False;
      Reloaded : Boolean              := False;
      begin
         if not Form_Is_Ours (Request, Response, Session) then return; end if;
         if not Unit_Exists (NAME) then
            Fail (Response, NOT_FOUND);
            return;
         elsif TEXT'Length > MAX_UNIT_SIZE then
            Fail (Response, PAYLOAD_TOO_LARGE);
            return;
         end if;
         Check (NAME, TEXT, Scratch_Of (Request), Output, Valid);
         if not Valid then
            Set (Session, "flash", Str_UTF8 ("Not saved: quadlet rejected it." & LF & Content (Output)));
            Free (Output);
            Render_Unit (Response, Session, NAME, TEXT, UNPROCESSABLE_CONTENT);
            return;
         end if;
         Clear (Output);
         Write (NAME, TEXT);
         Reload (Output, Reloaded);
         Redirect_With (Response, Session, "/units/" & NAME,
                        (if Reloaded then "Saved. Restart it to apply the change."
                         else "Saved, but daemon-reload failed:" & LF & Content (Output)));
         Free (Output);
      end;

   procedure Act (Request : Http_Request; Response : in out Http_Response) is
      Session   : Sparrow.Http.Session := Visitor (Request);
      NAME      : constant Str         := Parameter (Request, "name");
      ACTION    : constant Str         := Parameter (Request, "action");
      Output    : Buffer;
      Succeeded : Boolean              := False;
      begin
         if not Form_Is_Ours (Request, Response, Session) then return; end if;
         if not Unit_Exists (NAME) then
            Fail (Response, NOT_FOUND);
            return;
         end if;
         if ACTION = "delete" then
            if Form_Value (Request, "confirm") /= "yes" then
               Redirect_With (Response, Session, "/units/" & NAME, "Tick the box to confirm the delete.");
               return;
            end if;
            Control ("stop", NAME, Output, Succeeded);
            Remove (NAME);
            Clear (Output);
            Reload (Output, Succeeded);
            Redirect_With (Response, Session, "/", "Deleted " & NAME & ".");
         elsif ACTION = "start" or ACTION = "stop" or ACTION = "restart" then
            Control (ACTION, NAME, Output, Succeeded);
            if Header (Request, "HX-Request") = "true" then
               declare
                  Data : Binding_Set;
               begin
                  Bind_Unit_State (Data, NAME);
                  if not Succeeded then
                     Set (Data, "notice", Str_UTF8 ("systemctl " & ACTION & " failed:" & LF & Content (Output)));
                  end if;
                  Render_Fragment (Response, "unit_status", Data);
               end;
            else
               Redirect_With (Response, Session, "/units/" & NAME,
                              (if Succeeded then "" else "systemctl " & ACTION & " failed:" & LF & Content (Output)));
            end if;
         else
            Fail (Response, NOT_FOUND);
         end if;
         Free (Output);
      end;

   ---------------
   -- Assistant --
   ---------------

   CHAT_ID_BYTES : constant := 18;

   function Account_Of (Session : Sparrow.Http.Session) return Str
      is (if Has (Session, "user_name") then Str (Get (Session, "user_name")) else "unknown");

   function Chat_Of (Session : in out Sparrow.Http.Session) return Str is
      begin
         if not Has (Session, "chat") then
            Set (Session, "chat",
                 Str_UTF8 (Base64_Encode (Random_Secret (1..CHAT_ID_BYTES), Base64_Url_Safe)));
         end if;
         return Str (Get (Session, "chat"));
      end;

   procedure Send_Events (Response : in out Http_Response;
                          Session  : in out Sparrow.Http.Session;
                          Events   : Event_List) is
      begin
         Keep (Session, Response);
         Send (Response, OK, Str_UTF8 (To_Json (Events)), APPLICATION_JSON);
      end;

   function Assistant_Ready (Request  : Http_Request;
                             Response : in out Http_Response;
                             Session  : Sparrow.Http.Session;
                             Posted   : Boolean) return Boolean is
      begin
         if not Coop_Assistant.Enabled then
            Fail (Response, NOT_FOUND);
            return False;
         end if;
         return not Posted or else Form_Is_Ours (Request, Response, Session);
      end;

   procedure Assistant_History (Request : Http_Request; Response : in out Http_Response) is
      Session : Sparrow.Http.Session := Visitor (Request);
      Events  : Event_List;
      begin
         if not Assistant_Ready (Request, Response, Session, Posted => False) then return; end if;
         Coop_Assistant.History (Chat_Of (Session), Events);
         Send_Events (Response, Session, Events);
      end;

   procedure Assistant_Say (Request : Http_Request; Response : in out Http_Response) is
      Session : Sparrow.Http.Session := Visitor (Request);
      TEXT    : constant Str         := Trim (Form_Value (Request, "text"), Both);
      Events  : Event_List;
      begin
         if not Assistant_Ready (Request, Response, Session, Posted => True) then return; end if;
         if TEXT'Length not in 1..MAX_MESSAGE then
            Fail (Response, UNPROCESSABLE_CONTENT);
            return;
         end if;
         Coop_Audit.User_Said (Account_Of (Session), Chat_Of (Session), TEXT, Form_Value (Request, "page"));
         Coop_Assistant.Say (Chat_Of (Session), TEXT, Form_Value (Request, "page"), Scratch_Of (Request), Events);
         Send_Events (Response, Session, Events);
      end;

   procedure Assistant_Answer (Request : Http_Request; Response : in out Http_Response) is
      Session  : Sparrow.Http.Session := Visitor (Request);
      DECISION : constant Str         := Form_Value (Request, "decision");
      Events   : Event_List;
      begin
         if not Assistant_Ready (Request, Response, Session, Posted => True) then return; end if;
         if DECISION /= "allow" and DECISION /= "always" and DECISION /= "deny" then
            Fail (Response, UNPROCESSABLE_CONTENT);
            return;
         end if;
         Coop_Audit.User_Decided (Account_Of (Session), Chat_Of (Session), DECISION);
         Coop_Assistant.Answer (Chat_Of (Session), DECISION, Scratch_Of (Request), Events);
         Send_Events (Response, Session, Events);
      end;

   procedure Assistant_Reset (Request : Http_Request; Response : in out Http_Response) is
      Session : Sparrow.Http.Session := Visitor (Request);
      Events  : Event_List;
      begin
         if not Assistant_Ready (Request, Response, Session, Posted => True) then return; end if;
         Coop_Audit.User_Reset (Account_Of (Session), Chat_Of (Session));
         Coop_Assistant.Reset (Chat_Of (Session));
         Send_Events (Response, Session, Events);
      end;

   -------------
   -- Secrets --
   -------------

   procedure Secrets_Page (Request : Http_Request; Response : in out Http_Response) is
      Session : Sparrow.Http.Session := Visitor (Request);
      Data    : Binding_Set;
      Item    : Scope;
      begin
         Set (Data, "title", "Secrets");
         Set (Data, "name",  Str_UTF8 (Query_Value (Request, "name")));
         Set_Empty_List (Data, "secrets");
         for Stored of Coop_Secrets.List loop
            Item := Add_Item (Data, "secrets");
            Set (Data, "name",    Str_UTF8 (To_Str (Stored.Name)),    Item);
            Set (Data, "updated", Str_UTF8 (To_Str (Stored.Updated)), Item);
            Set (Data, "used_by", Str_UTF8 (To_Str (Stored.Used_By)), Item);
         end loop;
         Render (Response, Session, "secrets", Data);
      end;

   procedure Secret_Save (Request : Http_Request; Response : in out Http_Response) is
      Session   : Sparrow.Http.Session := Visitor (Request);
      NAME      : constant Str         := Trim (Form_Value (Request, "name"), Both);
      VALUE     : constant Str         := Form_Value (Request, "value");
      Output    : Buffer;
      Succeeded : Boolean              := False;
      begin
         if not Form_Is_Ours (Request, Response, Session) then return; end if;
         if not Coop_Secrets.Valid_Name (NAME) then
            Redirect_With (Response, Session, "/secrets",
                           "A secret's name is 1 to 64 letters, digits, '.', '_' or '-', starting with a letter or digit.");
            return;
         elsif VALUE'Length not in 1..Coop_Secrets.MAX_VALUE then
            Redirect_With (Response, Session, "/secrets?name=" & Percent_Encode (NAME), "Enter a value for " & NAME & ".");
            return;
         end if;
         Coop_Secrets.Store (NAME, VALUE, Output, Succeeded);
         Free (Output);
         Redirect_With (Response, Session, "/secrets",
                        (if Succeeded then "Saved secret " & NAME & ". Restart the units that use it to apply it."
                         else "Podman could not save " & NAME & "."));
      end;

   procedure Secret_Delete (Request : Http_Request; Response : in out Http_Response) is
      Session   : Sparrow.Http.Session := Visitor (Request);
      NAME      : constant Str         := Parameter (Request, "name");
      Output    : Buffer;
      Succeeded : Boolean              := False;
      begin
         if not Form_Is_Ours (Request, Response, Session) then return; end if;
         if not Coop_Secrets.Valid_Name (NAME) then
            Fail (Response, NOT_FOUND);
            return;
         end if;
         Coop_Secrets.Remove (NAME, Output, Succeeded);
         Redirect_With (Response, Session, "/secrets",
                        (if Succeeded then "Deleted secret " & NAME & "."
                         else "Podman could not delete " & NAME & ":" & LF & Content (Output)));
         if Header (Request, "HX-Request") = "true" then
            Response.Status := OK;
            Set_Header (Response, "HX-Redirect", "/secrets");
         end if;
         Free (Output);
      end;

   -----------
   -- Sites --
   -----------

   procedure Sites_Page (Request : Http_Request; Response : in out Http_Response) is
      Session : Sparrow.Http.Session := Visitor (Request);
      Data    : Binding_Set;
      Item    : Scope;
      begin
         Set (Data, "title",   "Sites");
         Set (Data, "domain",  Str_UTF8 (Coop_Sites.Domain));
         Set (Data, "dns",     Str_UTF8 (Coop_Sites.DNS_Address));
         Set (Data, "has_dns", Coop_Sites.DNS_Address /= "");
         Set (Data, "running", Coop_Sites.Proxy_Running);
         Set (Data, "trusted", Is_File (Coop_Sites.Root_Certificate));
         Set (Data, "name",    Str_UTF8 (Query_Value (Request, "name")));
         Set (Data, "port",    Str_UTF8 (Query_Value (Request, "port")));
         Set_Empty_List (Data, "sites");
         for Site of Coop_Sites.List loop
            Item := Add_Item (Data, "sites");
            Set (Data, "name",    Str_UTF8 (To_Str (Site.Name)),                           Item);
            Set (Data, "address", Str_UTF8 (Coop_Sites.Address_Of (To_Str (Site.Name))),   Item);
            Set (Data, "port",    Str_UTF8 (Trim (Image (Integer (Site.Port)), Both)),      Item);
         end loop;
         Render (Response, Session, "sites", Data);
      end;

   procedure Site_Save (Request : Http_Request; Response : in out Http_Response) is
      Session   : Sparrow.Http.Session := Visitor (Request);
      NAME      : constant Str         := To_Lower (Trim (Form_Value (Request, "name"), Both));
      Port      : Long                 := 0;
      Valid     : Boolean              := False;
      Output    : Buffer;
      Succeeded : Boolean              := False;
      begin
         if not Form_Is_Ours (Request, Response, Session) then return; end if;
         Parse_Decimal (Trim (Form_Value (Request, "port"), Both), Port, Valid);
         if not Coop_Sites.Valid_Name (NAME) then
            Redirect_With (Response, Session, "/sites",
                           "A site name is 1 to 63 lowercase letters, digits or dashes, not starting or ending with a dash.");
            return;
         elsif not Valid or else not Coop_Sites.Valid_Port (Port) then
            Redirect_With (Response, Session, "/sites?name=" & NAME,
                           "Enter the host port the service is published on. Ports 80 and 443 belong to Caddy.");
            return;
         end if;
         Coop_Sites.Set (NAME, Natural (Port), Output, Succeeded);
         Redirect_With (Response, Session, "/sites",
                        (if Succeeded then Coop_Sites.Address_Of (NAME) & " now forwards to port "
                                           & Trim (Image (Port), Both) & "."
                         else "Saved, but Caddy rejected the new configuration:" & LF & Content (Output)));
         Free (Output);
      end;

   procedure Site_Delete (Request : Http_Request; Response : in out Http_Response) is
      Session   : Sparrow.Http.Session := Visitor (Request);
      NAME      : constant Str         := Parameter (Request, "name");
      Output    : Buffer;
      Succeeded : Boolean              := False;
      begin
         if not Form_Is_Ours (Request, Response, Session) then return; end if;
         if not Coop_Sites.Valid_Name (NAME) then
            Fail (Response, NOT_FOUND);
            return;
         end if;
         Coop_Sites.Remove (NAME, Output, Succeeded);
         Redirect_With (Response, Session, "/sites",
                        (if Succeeded then "Removed " & Coop_Sites.Address_Of (NAME) & "."
                         else "Removed, but Caddy rejected the new configuration:" & LF & Content (Output)));
         if Header (Request, "HX-Request") = "true" then
            Response.Status := OK;
            Set_Header (Response, "HX-Redirect", "/sites");
         end if;
         Free (Output);
      end;

   procedure Root_Certificate (Request : Http_Request; Response : in out Http_Response) is
      PATH : constant Str := Coop_Sites.Root_Certificate;
      begin
         if not Is_File (PATH) or else Size (PATH) > 65_536 then
            Fail (Response, NOT_FOUND);
            return;
         end if;
         declare
            Text : Str (1..Natural (Size (PATH)));
            GOT  : constant Natural := Read_Part (PATH, 0, Text'Address, Text'Length);
         begin
            Set_Header (Response, "Content-Disposition", "attachment; filename=""coop-home-root.crt""");
            Send_Bytes (Response, OK, Text (1..GOT), "application/x-x509-ca-cert");
         end;
      end;

   ------------
   -- Health --
   ------------

   procedure Bind_Health (Data : in out Binding_Set) is
      use Coop_Health;
      NOW      : constant Snapshot := Current;
      CPU      : constant Natural  := Latest (NOW.Processor);
      MEMORY   : constant Natural  := Latest (NOW.Memory);
      USED     : constant Long     := NOW.Memory_Total - NOW.Memory_Available;
      TRAFFIC  : constant Long     := Scale_Of (Long (Natural'Max (Peak (NOW.Received), Peak (NOW.Sent))));
      LINK     : constant Long     := NOW.Link_Speed * 1000;
      Item     : Scope;
      Running  : Natural           := 0;
      begin
         Set (Data, "ready",          NOW.Ready);
         Set (Data, "width",          Long (GRAPH_WIDTH));
         Set (Data, "cpu",            Str_UTF8 (Trim (Image (Integer (CPU / 10)), Both) & " %"));
         Set (Data, "cpu_level",      Long (Level (Long (CPU), 1000)));
         Set (Data, "cpu_top",        Long (100 - Level (Long (CPU), 1000)));
         Set (Data, "cpu_points",     Str_UTF8 (Points (NOW.Processor, 1000)));
         Set (Data, "memory",         Str_UTF8 (Bytes (USED)));
         Set (Data, "memory_level",   Long (Level (Long (MEMORY), 1000)));
         Set (Data, "memory_top",     Long (100 - Level (Long (MEMORY), 1000)));
         Set (Data, "memory_points",  Str_UTF8 (Points (NOW.Memory, 1000)));
         Set (Data, "memory_percent", Str_UTF8 (Percent (MEMORY)));
         Set (Data, "memory_total",   Str_UTF8 (Bytes (NOW.Memory_Total)));
         Set (Data, "memory_free",    Str_UTF8 (Bytes (NOW.Memory_Available)));
         Set (Data, "memory_cached",  Str_UTF8 (Bytes (NOW.Memory_Cached)));
         Set (Data, "swap",           Str_UTF8 (Bytes (NOW.Swap_Total - NOW.Swap_Free) & " / " & Bytes (NOW.Swap_Total)));
         Set (Data, "link",           Str_UTF8 (To_Str (NOW.Link)));
         Set (Data, "link_speed",     Str_UTF8 (if NOW.Link_Speed > 0 then Bits (LINK) else "unknown"));
         Set (Data, "link_level",     Long (Level (Long (Latest (NOW.Received)) + Long (Latest (NOW.Sent)), LINK)));
         Set (Data, "link_top",       Long (100 - Level (Long (Latest (NOW.Received)) + Long (Latest (NOW.Sent)), LINK)));
         Set (Data, "received",       Str_UTF8 (Bits (Long (Latest (NOW.Received)))));
         Set (Data, "sent",           Str_UTF8 (Bits (Long (Latest (NOW.Sent)))));
         Set (Data, "traffic_scale",  Str_UTF8 (Bits (TRAFFIC)));
         Set (Data, "received_points", Str_UTF8 (Points (NOW.Received, TRAFFIC)));
         Set (Data, "sent_points",    Str_UTF8 (Points (NOW.Sent, TRAFFIC)));
         Set (Data, "uptime",         Str_UTF8 (Duration_Image (NOW.Uptime)));
         Set (Data, "load",           Str_UTF8 (To_Str (NOW.Load_Average)));
         Set (Data, "threads",        NOW.Threads);
         Set (Data, "cores",          Long (NOW.Cores));
         Set (Data, "heat",           NOW.Temperature >= 0);
         Set (Data, "temperature",    Str_UTF8 (Trim (Image (NOW.Temperature / 1000), Both)));
         Set_Empty_List (Data, "disks");
         for I in 1..NOW.Disk_Count loop
            declare
               DISK   : Disk_Info renames NOW.Disks (I);
               ACTIVE : constant Natural := Latest (DISK.Active);
            begin
               Item := Add_Item (Data, "disks");
               Set (Data, "name",   Str_UTF8 (To_Str (DISK.Name)), Item);
               Set (Data, "mount",  Str_UTF8 (if Length (DISK.Mount) = 0 then "" else " (" & To_Str (DISK.Mount) & ")"), Item);
               Set (Data, "active", Str_UTF8 (Trim (Image (Integer (ACTIVE / 10)), Both) & " %"), Item);
               Set (Data, "level",  Long (Level (Long (ACTIVE), 1000)), Item);
               Set (Data, "top",    Long (100 - Level (Long (ACTIVE), 1000)), Item);
               Set (Data, "points", Str_UTF8 (Points (DISK.Active, 1000)), Item);
               Set (Data, "reads",  Str_UTF8 (Bytes (DISK.Read_Rate) & "/s"), Item);
               Set (Data, "writes", Str_UTF8 (Bytes (DISK.Write_Rate) & "/s"), Item);
            end;
         end loop;
         Set_Empty_List (Data, "mounts");
         for I in 1..NOW.Mount_Count loop
            declare
               MOUNT : Mount_Info renames NOW.Mounts (I);
               FILL  : constant Natural := Level (MOUNT.Used, MOUNT.Size);
            begin
               Item := Add_Item (Data, "mounts");
               Set (Data, "target", Str_UTF8 (To_Str (MOUNT.Target)), Item);
               Set (Data, "used",   Str_UTF8 (Bytes (MOUNT.Used) & " of " & Bytes (MOUNT.Size)), Item);
               Set (Data, "fill",   Long (FILL), Item);
               Set (Data, "full",   FILL >= 90, Item);
            end;
         end loop;
         Set_Empty_List (Data, "containers");
         for I in 1..NOW.Container_Count loop
            Item    := Add_Item (Data, "containers");
            Running := Running + 1;
            Set (Data, "name",   Str_UTF8 (To_Str (NOW.Containers (I).Name)), Item);
            Set (Data, "cpu",    Str_UTF8 (Percent (NOW.Containers (I).Load)), Item);
            Set (Data, "memory", Str_UTF8 (To_Str (NOW.Containers (I).Memory)), Item);
         end loop;
         Set (Data, "running", Long (Running));
      end;

   procedure Health_Page (Request : Http_Request; Response : in out Http_Response) is
      Session : Sparrow.Http.Session := Visitor (Request);
      Data    : Binding_Set;
      begin
         Set (Data, "title", "Performance");
         Bind_Health (Data);
         Render (Response, Session, "health", Data);
      end;

   procedure Health_Fragment (Request : Http_Request; Response : in out Http_Response) is
      Data : Binding_Set;
      begin
         Bind_Health (Data);
         Render_Fragment (Response, "performance", Data);
      end;

   -------------
   -- Log on --
   -------------

   procedure Login_Form (Request : Http_Request; Response : in out Http_Response) is
      Session : Sparrow.Http.Session := Visitor (Request);
      Data    : Binding_Set;
      begin
         if Signed_In (Request, Session) then
            Redirect_With (Response, Session, "/", "");
            return;
         end if;
         Set (Data, "title", "Log On");
         Set (Data, "first", not Coop_Accounts.Any_Accounts (Worker (Request)));
         Render (Response, Session, "login", Data);
      end;

   function Client_Key (Request : Http_Request) return Str is
      PEER      : constant Str     := Client_Address (Request);
      FORWARDED : constant Str     := Header (Request, "X-Forwarded-For");
      COMMA     : constant Natural := Index (FORWARDED, ",", Backward);
      begin
         if (PEER = "127.0.0.1" or else PEER = "::1") and then FORWARDED'Length > 0 then
            return Trim ((if COMMA = 0 then FORWARDED else FORWARDED (COMMA + 1..FORWARDED'Last)), Both);
         end if;
         return PEER;
      end;

   procedure Login (Request : Http_Request; Response : in out Http_Response) is
      Session : Sparrow.Http.Session := Visitor (Request);
      AFTER   : constant Str         := Str (Get (Session, "after_login"));
      Id      : Long                 := 0;
      Stamp   : Natural              := 0;
      Name    : Str_Unbound;
      begin
         if not Form_Is_Ours (Request, Response, Session) then
            return;
         end if;
         Coop_Accounts.Check (Worker (Request), Trim (Form_Text (Request, "name"), Both),
                              Form_Value (Request, "password"),
                              Id, Stamp, Name);
         if Id = 0 then
            Log_Warning (Request, "log on failed", Sparrow.Telemetry.Field ("name", Form_Value (Request, "name")),
                                                   Sparrow.Telemetry.Field ("client", Client_Key (Request)));
            Redirect_With (Response, Session, "/login", "That name and password do not match.");
            return;
         end if;
         Clear (Session);
         Set (Session, "user_id",   Str_UTF8 (Trim (Image (Id), Both)));
         Set (Session, "user_name", Str_UTF8 (To_Str (Name)));
         Set (Session, "seen",      Str_UTF8 (Trim (Image (Long (Sparrow.Http.Now (Request))), Both)));
         Set_Generation (Session, Stamp);
         Renew (Session);
         Log_Info (Request, "logged on", Sparrow.Telemetry.Field ("user", To_Str (Name)));
         Redirect_With (Response, Session, (if Safe_Destination (AFTER) then AFTER else "/"), "");
      end;

   procedure Logout (Request : Http_Request; Response : in out Http_Response) is
      Session : Sparrow.Http.Session := Visitor (Request);
      begin
         if Form_Is_Ours (Request, Response, Session) then
            Clear (Session);
            Renew (Session);
            Redirect_With (Response, Session, "/login", "You have logged off.");
         end if;
      end;

end;
