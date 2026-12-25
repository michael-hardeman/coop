with Coop_Images;
with Coop_Json;    use Coop_Json;
with Coop_Policy;
with Coop_Secrets; use Coop_Secrets;
with Coop_Sites;   use Coop_Sites;
with Coop_Units;   use Coop_Units;
with Coop_Updates;

package body Coop_Tools is

   ANIMATIONS : constant Str :=
      "Congratulate,Thinking,Explain,GetAttention,Wave,Writing,Searching,Alert,GetTechy,Print,SendMail,"
      & "EmptyTrash,CheckingSomething,GetWizardy,GetArtsy,Save,Processing,GestureUp,GestureDown,"
      & "GestureLeft,GestureRight,Greeting,GoodBye";

   -------------
   -- Schemas --
   -------------

   function Quoted (Text : Str) return Str is ("""" & Text & """");

   function Text_Property (Name, About : Str) return Str
      is (Quoted (Name) & ":{""type"":""string"",""description"":" & Quoted (About) & "}");

   function Choice_Property (Name, About, Choices : Str) return Str is
      Result : Str_Unbound := To_Str_Unbound (Quoted (Name) & ":{""type"":""string"",""description"":" & Quoted (About)
                                              & ",""enum"":[");
      First  : Positive    := Choices'First;
      Ended  : Natural;
      begin
         loop
            Ended := Index (Choices, ",", First);
            if Ended = 0 then Ended := Choices'Last + 1; end if;
            if First > Choices'First then Append (Result, ","); end if;
            Append (Result, Quoted (Choices (First..Ended - 1)));
            exit when Ended > Choices'Last;
            First := Ended + 1;
         end loop;
         return To_Str (Result) & "]}";
      end;

   function Object (Properties, Required : Str) return Str
      is ("{""type"":""object"",""properties"":{" & Properties & "},""required"":[" & Required & "],"
          & """additionalProperties"":false}");

   UNIT_NAME : constant Str := Text_Property ("name", "Unit file name with its extension, such as jellyfin.container");
   UNIT_TEXT : constant Str := Text_Property ("content", "The whole unit file, in systemd unit syntax");
   IMAGE_NAME : constant Str := Text_Property ("image", "Image with its registry and optionally a tag, such as "
                                                       & "codeberg.org/forgejo/forgejo:15-rootless");
   SITE_NAME : constant Str := Text_Property ("name", "Site name of lowercase letters, digits and dashes, such as "
                                                      & "vault for https://vault.home.arpa");
   SITE_PORT : constant Str := """port"":{""type"":""integer"",""description"":""The host port the service is "
                               & "published on, such as 8081""}";

   function Name_Of (Item : Tool) return Str
      is (case Item is
            when List_Units   => "list_units",
            when List_Secrets => "list_secrets",
            when List_Sites   => "list_sites",
            when Set_Site     => "set_site",
            when Remove_Site  => "remove_site",
            when Read_Unit    => "read_unit",
            when Unit_Logs    => "unit_logs",
            when Create_Unit  => "create_unit",
            when Write_Unit   => "write_unit",
            when Start_Unit   => "start_unit",
            when Stop_Unit    => "stop_unit",
            when Restart_Unit => "restart_unit",
            when Delete_Unit  => "delete_unit",
            when Show_Page    => "show_page",
            when Animate       => "animate",
            when Search_Images => "search_images",
            when List_Tags     => "list_tags",
            when Inspect_Image => "inspect_image",
            when Image_Docs    => "image_docs");

   function Policy_Of (Item : Tool) return Policy
      is (case Item is
            when List_Units | List_Secrets | List_Sites | Read_Unit | Unit_Logs | Show_Page | Animate
               | Search_Images | List_Tags | Inspect_Image | Image_Docs => Automatic,
            when Create_Unit | Write_Unit | Start_Unit | Stop_Unit | Restart_Unit | Set_Site | Remove_Site => Ask_First,
            when Delete_Unit => Always_Ask);

   function Description (Item : Tool) return Str
      is (case Item is
            when List_Units   => "List every Quadlet unit file with its systemd service, its state, its container's state and, "
                                 & "for a unit in trouble, an ERROR line with the reason.",
            when List_Secrets => "List the names of the secrets stored on the Secrets page and which units use them. "
                                 & "Secret values are never available to you.",
            when List_Sites   => "List the HTTPS sites: each https://NAME.home.arpa address and the host port it "
                                 & "forwards to.",
            when Set_Site     => "Give a service an HTTPS address, https://NAME.home.arpa, forwarding to a host port "
                                 & "on this server; replaces the site of the same name. The user is asked to approve it.",
            when Remove_Site  => "Remove an HTTPS site. The user is asked to approve it.",
            when Read_Unit    => "Read the contents of one unit file.",
            when Unit_Logs    => "Read the most recent journal lines of a unit's service.",
            when Create_Unit  => "Create a new unit file from its whole content. Quadlet checks it first and "
                                 & "rejects invalid files. The user is asked to approve it.",
            when Write_Unit   => "Replace the contents of an existing unit file. Quadlet checks it first and "
                                 & "rejects invalid files. The user is asked to approve it. Restart the unit "
                                 & "afterwards to apply the change. To update a protected unit, change only its Image= "
                                 & "line to the digest list_units reports as an update; Coop then restarts it itself.",
            when Start_Unit   => "Start a unit's service. The user is asked to approve it.",
            when Stop_Unit    => "Stop a unit's service. The user is asked to approve it.",
            when Restart_Unit => "Restart a unit's service. The user is asked to approve it.",
            when Delete_Unit  => "Stop a unit's service and delete its unit file. The user is always asked.",
            when Show_Page    => "Take the user to a page of Coop: / for the unit list, /new for the new unit "
                                 & "form, /secrets for secrets, /sites for HTTPS sites, /health for the "
                                 & "CPU, memory, disk and network graphs, or /units/NAME for one unit.",
            when Animate      => "Play one of your animations for flair.",
            when Search_Images => "Search Docker Hub and quay.io for container images by a word such as forgejo. "
                                  & "Shows which results are official. Projects that publish elsewhere, such as "
                                  & "ghcr.io or codeberg.org, are not found here; their image_docs name the image.",
            when List_Tags     => "List the tags that really exist for an image repository on any registry, "
                                  & "sorted by version with the newest last. Give a filter such as rootless or 15 "
                                  & "to narrow a long list.",
            when Inspect_Image => "Read an image's configuration from its registry without pulling it: the user "
                                  & "it runs as, the container ports it exposes, the volume paths that hold its "
                                  & "data, default environment and labels, and the Image= line that pins it by "
                                  & "digest.",
            when Image_Docs    => "Read an image's documentation: its Docker Hub description or its project's "
                                  & "README. Give a topic such as volumes, environment, ports or rootless to get "
                                  & "only the passages about it.");

   function Parameters (Item : Tool) return Str
      is (case Item is
            when List_Units | List_Secrets | List_Sites => Object ("", ""),
            when Set_Site => Object (SITE_NAME & "," & SITE_PORT, """name"",""port"""),
            when Remove_Site => Object (SITE_NAME, """name"""),
            when Read_Unit | Unit_Logs | Start_Unit | Stop_Unit | Restart_Unit | Delete_Unit =>
               Object (UNIT_NAME, """name"""),
            when Write_Unit => Object (UNIT_NAME & "," & UNIT_TEXT, """name"",""content"""),
            when Create_Unit =>
               Object (Text_Property ("name", "Base name without extension, such as jellyfin")
                       & "," & Choice_Property ("kind", "Kind of unit", "container,pod,network,volume,kube,image,build")
                       & "," & UNIT_TEXT,
                       """name"",""kind"",""content"""),
            when Show_Page => Object (Text_Property ("path", "Page path"), """path"""),
            when Animate   => Object (Choice_Property ("name", "Animation", ANIMATIONS), """name"""),
            when Search_Images => Object (Text_Property ("query", "One word to search for, such as forgejo"),
                                          """query"""),
            when List_Tags     => Object (IMAGE_NAME & "," & Text_Property ("filter", "Only tags containing this "
                                                                                     & "text; empty for all"),
                                          """image"",""filter"""),
            when Inspect_Image => Object (IMAGE_NAME, """image"""),
            when Image_Docs    => Object (IMAGE_NAME & "," & Text_Property ("topic", "Only passages mentioning this "
                                                                                    & "word; empty for the start"),
                                          """image"",""topic"""));

   procedure Find (Name : Str; Item : in out Tool; Found : in out Boolean) is
      begin
         Found := False;
         for Candidate in Tool loop
            if Name_Of (Candidate) = Name then
               Item  := Candidate;
               Found := True;
               return;
            end if;
         end loop;
      end;

   -----------
   -- Texts --
   -----------

   -- A write that only moves a protected unit to the image its tracked tag points at now. Coop saves it and
   -- restarts the unit in one approved step, since Clippy may not restart a protected unit that works.
   function Protected_Update (File_Name, Content : Str) return Boolean
      is (Coop_Policy.Protected_Unit (File_Name) and then Coop_Units.Valid_Name (File_Name)
          and then Unit_Exists (File_Name) and then Coop_Updates.Applies_Update (Read (File_Name), Content));

   function Update_Line (File_Name : Str) return Str is
      NOTE : constant Str := Coop_Updates.Update_Note (Read (File_Name));
      begin
         return (if NOTE'Length = 0 then "" else LF & "    " & NOTE);
      end;

   function Request_Text (Item : Tool; Arguments : Str) return Str is
      NAME : constant Str := Field (Arguments, "name");
      begin
         case Item is
            when Create_Unit  => return "Create " & NAME & "." & Field (Arguments, "kind") & "?";
            when Write_Unit   =>
               if Protected_Update (NAME, Normalize (Field (Arguments, "content"))) then
                  declare
                     VERSION : constant Str := To_Str (Coop_Updates.Advise (Read (NAME)).Version);
                  begin
                     return "Update " & NAME & (if VERSION'Length = 0 then "" else " to " & VERSION)
                            & " and restart it? Read the release notes first.";
                  end;
               end if;
               return "Save these changes to " & NAME & "?";
            when Start_Unit   => return "Start " & NAME & "?";
            when Stop_Unit    => return "Stop " & NAME & "?";
            when Restart_Unit => return "Restart " & NAME & "?";
            when Delete_Unit  => return "Delete " & NAME & "? Its service is stopped and the file removed.";
            when Set_Site     => return "Serve " & Address_Of (NAME) & " from port "
                                        & Trim (Image (Number (Arguments, "port")), Both) & "?";
            when Remove_Site  => return "Remove the site " & Address_Of (NAME) & "?";
            when others       => return "Run " & Name_Of (Item) & "?";
         end case;
      end;

   function Request_Body (Item : Tool; Arguments : Str) return Str is
      NAME    : constant Str := Field (Arguments, "name");
      CONTENT : constant Str := Normalize (Field (Arguments, "content"));
      begin
         if Item = Write_Unit and then Coop_Units.Valid_Name (NAME) and then Unit_Exists (NAME) then
            return "Changes:" & LF & Coop_Policy.Changes (Read (NAME), CONTENT) & LF & "Whole file:" & LF & CONTENT;
         elsif Item in Create_Unit | Write_Unit then
            return Field (Arguments, "content");
         end if;
         return "";
      end;

   function Unit_File (Item : Tool; Arguments : Str) return Str
      is (if Item = Create_Unit then Field (Arguments, "name") & "." & Field (Arguments, "kind")
          else Field (Arguments, "name"));

   function Broken (File_Name : Str) return Boolean is
      begin
         if not Coop_Units.Valid_Name (File_Name) or else not Unit_Exists (File_Name) then
            return False;
         end if;
         declare
            Found : constant State_List := States ((1 => To_Str_Unbound (File_Name)));
         begin
            return Lamp_Of (Found (Found'First)) = Lamp_Bad;
         end;
      end;

   function Refusal (Item : Tool; Arguments : Str) return Str is
      FILE_NAME : constant Str := Unit_File (Item, Arguments);
      begin
         case Item is
            when Create_Unit =>
               return Coop_Policy.Unit_Refusal (FILE_NAME, Normalize (Field (Arguments, "content")), "");
            when Write_Unit =>
               return Coop_Policy.Unit_Refusal
                  (FILE_NAME, Normalize (Field (Arguments, "content")),
                   (if Coop_Units.Valid_Name (FILE_NAME) and then Unit_Exists (FILE_NAME) then Read (FILE_NAME) else ""),
                   Broken => Coop_Policy.Protected_Unit (FILE_NAME) and then Broken (FILE_NAME),
                   Update => Protected_Update (FILE_NAME, Normalize (Field (Arguments, "content"))));
            when Stop_Unit   => return Coop_Policy.Control_Refusal ("stop", FILE_NAME);
            when Restart_Unit => return Coop_Policy.Control_Refusal
                                           ("restart", FILE_NAME,
                                            Broken => Coop_Policy.Protected_Unit (FILE_NAME) and then Broken (FILE_NAME));
            when Delete_Unit  => return Coop_Policy.Control_Refusal ("delete", FILE_NAME);
            when others       => return "";
         end case;
      end;

   function Scope_Of (Item : Tool; Arguments : Str) return Str is (Name_Of (Item) & ":" & Unit_File (Item, Arguments));

   function Must_Ask (Item : Tool; Arguments : Str) return Boolean
      is (Policy_Of (Item) = Always_Ask
          or else (Policy_Of (Item) = Ask_First and then Coop_Policy.Protected_Unit (Unit_File (Item, Arguments))));

   function Reads_Outside_Text (Item : Tool) return Boolean
      is (Item in List_Units | Read_Unit | Unit_Logs | Search_Images | List_Tags | Inspect_Image | Image_Docs);

   function Busy_Text (Item : Tool; Arguments : Str) return Str is
      ARGUMENT : constant Str := (case Item is
                                    when List_Units | List_Secrets | List_Sites => "",
                                    when Show_Page  => Field (Arguments, "path"),
                                    when Search_Images => Field (Arguments, "query"),
                                    when List_Tags | Inspect_Image | Image_Docs => Field (Arguments, "image"),
                                    when others     => Field (Arguments, "name"));
      begin
         return Name_Of (Item) & "(" & ARGUMENT & ")";
      end;

   ---------------
   -- Execution --
   ---------------

   function Clip (Text : Str) return Str
      is (if Text'Length <= MAX_RESULT then Text else "..." & Text (Text'Last - MAX_RESULT + 1..Text'Last));

   function Unit_Listing return Str is
      UNITS  : constant Name_List  := Names;
      STATE  : constant State_List := States (UNITS);
      Result : Str_Unbound;
      begin
         if UNITS'Length = 0 then return "There are no unit files yet in " & Directory & "."; end if;
         for I in UNITS'Range loop
            Append (Result, To_Str (UNITS (I)) & "  " & Service_Of (To_Str (UNITS (I))) & "  service "
                            & Describe (STATE (I)) & ", restarts " & To_Str (STATE (I).Restarts)
                            & (if Length (STATE (I).Container) = 0 then ", no container"
                               else ", container " & To_Str (STATE (I).Status)
                                    & (if Length (STATE (I).Ports) = 0 then "" else ", ports " & To_Str (STATE (I).Ports)))
                            & (if Troubled (STATE (I)) then LF & "    ERROR: " & To_Str (STATE (I).Problem) else "")
                            & Update_Line (To_Str (UNITS (I)))
                            & LF);
         end loop;
         return To_Str (Result);
      end;

   function Site_Listing return Str is
      SITES  : constant Site_List := Coop_Sites.List;
      Result : Str_Unbound;
      begin
         if SITES'Length = 0 then return "No HTTPS sites yet."; end if;
         for Item of SITES loop
            Append (Result, Address_Of (To_Str (Item.Name)) & "  ->  port "
                            & Trim (Image (Integer (Item.Port)), Both) & LF);
         end loop;
         return To_Str (Result) & (if Proxy_Running then "" else "Caddy is not running right now." & LF);
      end;

   function Secret_Listing return Str is
      ITEMS  : constant Secret_List := List;
      Result : Str_Unbound;
      begin
         if ITEMS'Length = 0 then return "No secrets are stored yet. The user adds them on the Secrets page."; end if;
         for Item of ITEMS loop
            Append (Result, To_Str (Item.Name) & "  used by: "
                            & (if Length (Item.Used_By) = 0 then "nothing" else To_Str (Item.Used_By)) & LF);
         end loop;
         return To_Str (Result);
      end;

   function Resolve_Page (Path : Str) return Str is
      PREFIX : constant Str := "/units/";
      begin
         if Path = "/" or else Path = "/new" or else Path = "/secrets" or else Path = "/sites" or else Path = "/health" then return Path; end if;
         if not Starts_With (Path, PREFIX) then return ""; end if;
         declare
            NAME : constant Str := Path (Path'First + PREFIX'Length..Path'Last);
         begin
            if Unit_Exists (NAME) then return Path; end if;
            for Kind in Unit_Kind loop
               if Unit_Exists (NAME & "." & Extension (Kind)) then
                  return PREFIX & NAME & "." & Extension (Kind);
               end if;
            end loop;
         end;
         return "";
      end;

   procedure Save_Checked (Name, Text, Scratch : Str; Result : in out Str_Unbound) is
      Output   : Buffer;
      Valid    : Boolean := False;
      Reloaded : Boolean := False;
      begin
         Check (Name, Text, Scratch, Output, Valid);
         if not Valid then
            Result := To_Str_Unbound ("Quadlet rejected " & Name & ", nothing was saved:" & LF & Clip (Content (Output)));
         else
            Clear (Output);
            Write (Name, Text);
            Reload (Output, Reloaded);
            declare
               MISSING : constant Str := Missing_Folders (Text);
               WARNING : constant Str :=
                  (if MISSING'Length = 0 then ""
                   else " These host folders do not exist and Coop could not create them, so the unit cannot start "
                        & "until they do: " & MISSING & ". Coop creates folders only under ${COOP_VOLUMES} and inside "
                        & "an existing folder on the NAS; anything else needs the user, as the server guide describes.");
               RELOAD  : constant Str := (if Reloaded then "" else " daemon-reload failed: " & Clip (Content (Output)));
            begin
               Result := To_Str_Unbound ("Saved " & Name & "." & RELOAD & WARNING);
            end;
         end if;
         Free (Output);
      end;

   procedure Execute (Item      : Tool;
                      Arguments : Str;
                      Scratch   : Str;
                      Result    : in out Str_Unbound;
                      Events    : in out Event_List) is
      NAME      : constant Str := Field (Arguments, "name");
      REFUSED   : constant Str := Refusal (Item, Arguments);
      Output    : Buffer;
      Succeeded : Boolean      := False;
      begin
         if REFUSED'Length > 0 then
            Result := To_Str_Unbound (REFUSED);
            return;
         end if;
         case Item is
            when List_Units =>
               Result := To_Str_Unbound (Unit_Listing);
            when List_Secrets =>
               Result := To_Str_Unbound (Secret_Listing);
            when List_Sites =>
               Result := To_Str_Unbound (Site_Listing);
            when Set_Site | Remove_Site =>
               declare
                  PORT : constant Long := Number (Arguments, "port");
               begin
                  if not Coop_Sites.Valid_Name (NAME) then
                     Result := To_Str_Unbound ("Invalid site name. Use lowercase letters, digits and dashes.");
                  elsif Item = Set_Site and then not Valid_Port (PORT) then
                     Result := To_Str_Unbound ("Invalid port. Use the service's host port; 80 and 443 belong to Caddy.");
                  else
                     if Item = Set_Site then
                        Coop_Sites.Set (NAME, Natural (PORT), Output, Succeeded);
                     else
                        Coop_Sites.Remove (NAME, Output, Succeeded);
                     end if;
                     declare
                        PENDING : constant Str := (if Proxy_Running then ""
                                                   else " Caddy is not running, so it applies when caddy starts.");
                     begin
                        if not Succeeded then
                           Result := To_Str_Unbound ("Caddy rejected the change: " & Clip (Content (Output)));
                        elsif Item = Set_Site then
                           Result := To_Str_Unbound (Address_Of (NAME) & " now forwards to port "
                                                     & Trim (Image (PORT), Both) & "." & PENDING);
                        else
                           Result := To_Str_Unbound ("Removed " & Address_Of (NAME) & "." & PENDING);
                        end if;
                     end;
                  end if;
               end;
            when Show_Page =>
               declare
                  PATH : constant Str := Resolve_Page (Field (Arguments, "path"));
               begin
                  if PATH'Length > 0 then
                     Add (Events, Navigate_Event, PATH);
                     Result := To_Str_Unbound ("The page " & PATH & " opens after your reply.");
                  else
                     Result := To_Str_Unbound ("There is no page " & Field (Arguments, "path")
                                               & ". The user was not moved; tell them so.");
                  end if;
               end;
            when Search_Images =>
               declare
                  QUERY : constant Str := Field (Arguments, "query");
               begin
                  Result := To_Str_Unbound (if Coop_Images.Valid_Query (QUERY) then Coop_Images.Search (QUERY)
                                            else "Search for one word of letters, digits, '.', '_' or '-'.");
               end;
            when List_Tags | Inspect_Image | Image_Docs =>
               declare
                  IMAGE : constant Str := Field (Arguments, "image");
               begin
                  if not Coop_Images.Valid_Reference (IMAGE) then
                     Result := To_Str_Unbound ("Invalid image name. Write it like registry/owner/name:tag.");
                  elsif Item = List_Tags then
                     Result := To_Str_Unbound (Coop_Images.Tags (IMAGE, Field (Arguments, "filter")));
                  elsif Item = Inspect_Image then
                     Result := To_Str_Unbound (Coop_Images.Inspect (IMAGE));
                  else
                     Result := To_Str_Unbound (Coop_Images.Docs (IMAGE, Field (Arguments, "topic")));
                  end if;
               end;
            when Animate =>
               Add (Events, Animate_Event, NAME);
               Result := To_Str_Unbound ("Playing " & NAME & ".");
            when Create_Unit =>
               declare
                  KIND_NAME : constant Str := Field (Arguments, "kind");
                  TEXT      : constant Str := Normalize (Field (Arguments, "content"));
                  Known     : Boolean      := False;
               begin
                  for Kind in Unit_Kind loop
                     if Extension (Kind) = KIND_NAME and then Valid_Base (NAME) then
                        Known := True;
                        declare
                           FILE_NAME : constant Str := NAME & "." & KIND_NAME;
                        begin
                           if Unit_Exists (FILE_NAME) then
                              Result := To_Str_Unbound (FILE_NAME & " already exists; use write_unit to change it.");
                           elsif TEXT'Length = 0 then
                              Result := To_Str_Unbound ("Nothing was created: write the whole unit file in content.");
                           else
                              Save_Checked (FILE_NAME, TEXT, Scratch, Result);
                           end if;
                        end;
                     end if;
                  end loop;
                  if not Known then
                     Result := To_Str_Unbound ("Invalid name or kind. A name is letters, digits, '.', '_' or '-'.");
                  end if;
               end;
            when others =>
               if not Unit_Exists (NAME) then
                  Result := To_Str_Unbound ("There is no unit file named " & NAME & ". Call list_units to see them.");
                  return;
               end if;
               case Item is
                  when Read_Unit =>
                     Result := To_Str_Unbound (Clip (Read (NAME)));
                  when Unit_Logs =>
                     Logs (NAME, Output);
                     Result := To_Str_Unbound (Clip (Content (Output)));
                  when Write_Unit =>
                     declare
                        TEXT   : constant Str     := Normalize (Field (Arguments, "content"));
                        UPDATE : constant Boolean := Protected_Update (NAME, TEXT);
                     begin
                        Save_Checked (NAME, TEXT, Scratch, Result);
                        if UPDATE and then Read (NAME) = TEXT then
                           Control ("restart", NAME, Output, Succeeded);
                           Append (Result, (if Succeeded then " Restarted " & Service_Of (NAME) & " on the new image; "
                                                              & "check list_units or unit_logs that it came back."
                                            else " The restart failed: " & Clip (Content (Output))));
                        end if;
                     end;
                  when Start_Unit | Stop_Unit | Restart_Unit =>
                     declare
                        ACTION : constant Str := (case Item is
                                                    when Start_Unit => "start",
                                                    when Stop_Unit  => "stop",
                                                    when others     => "restart");
                     begin
                        Control (ACTION, NAME, Output, Succeeded);
                        Result := To_Str_Unbound (if Succeeded then "systemctl " & ACTION & " " & Service_Of (NAME)
                                                                    & " was accepted. It may take a moment; check "
                                                                    & "list_units or unit_logs."
                                                  else "systemctl " & ACTION & " failed: " & Clip (Content (Output)));
                     end;
                  when Delete_Unit =>
                     Control ("stop", NAME, Output, Succeeded);
                     Remove (NAME);
                     Clear (Output);
                     Reload (Output, Succeeded);
                     Result := To_Str_Unbound ("Deleted " & NAME & ".");
                  when others =>
                     null;
               end case;
         end case;
         Free (Output);
      end;

end;
