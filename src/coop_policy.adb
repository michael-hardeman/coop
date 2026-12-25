with Coop_Images;
with Coop_Secrets;
with Coop_Units; use Coop_Units;

package body Coop_Policy is

   PROTECTED_LIST : constant Str :=
      " " & Sparrow.Environment ("COOP_PROTECTED",
                                 Default => "caddy.container pihole.container vaultwarden.container "
                                            & "gluetun.container forgejo.container") & " ";
   SHARED_LIST    : constant Str :=
      " " & Sparrow.Environment ("COOP_SHARED", Default => "/srv/nas/media /srv/nas/family/images") & " ";
   VOLUMES_KEY    : constant Str := "${COOP_VOLUMES}/";

   UNIT_KEYS      : constant Str := "|Description|Documentation|After|Before|Wants|Requires|BindsTo|PartOf|Conflicts|"
                                    & "RequiresMountsFor|X-Coop-Track|StartLimitIntervalSec|StartLimitBurst|";
   SERVICE_KEYS   : constant Str := "|Restart|RestartSec|TimeoutStartSec|TimeoutStopSec|";
   INSTALL_KEYS   : constant Str := "|WantedBy|RequiredBy|";
   CONTAINER_KEYS : constant Str := "|Image|ContainerName|Pod|Network|PublishPort|Volume|Tmpfs|Environment|Secret|"
                                    & "Exec|Entrypoint|User|Group|UserNS|WorkingDir|HostName|Label|Annotation|"
                                    & "HealthCmd|HealthInterval|HealthRetries|HealthStartPeriod|HealthTimeout|"
                                    & "HealthOnFailure|Notify|Timezone|ReadOnly|ReadOnlyTmpfs|NoNewPrivileges|"
                                    & "DropCapability|ShmSize|Ulimit|StopTimeout|StopSignal|Pull|LogDriver|LogOpt|"
                                    & "ExposeHostPort|IP|IP6|DNS|DNSSearch|DNSOption|AddHost|Memory|PidsLimit|"
                                    & "StartWithPod|ServiceName|RunInit|";
   POD_KEYS       : constant Str := "|PodName|Network|PublishPort|Volume|ShmSize|ServiceName|AddHost|DNS|DNSSearch|"
                                    & "DNSOption|IP|IP6|Label|";
   NETWORK_KEYS   : constant Str := "|NetworkName|Subnet|Gateway|IPRange|Internal|IPv6|DNS|Label|DisableDNS|";
   VOLUME_KEYS    : constant Str := "|VolumeName|Label|User|Group|";
   IMAGE_KEYS     : constant Str := "|Image|";

   FLAGGED_IMAGES : constant Str := "|cloudflared|tailscale|ngrok|frpc|frps|chisel|bore|zrok|zerotier|netbird|"
                                    & "headscale|wg-easy|openvpn|wireguard|gost|openssh|sshd|ttyd|wetty|gotty|"
                                    & "shellinabox|code-server|guacamole|portainer|watchtower|xmrig|rustdesk|"
                                    & "meshcentral|kasm|socat|netcat|ncat|";
   FLAGGED_WORDS  : constant Str := "#/dev/tcp#/dev/udp# nc # ncat#socat#| sh#|sh#| bash#|bash#bash -i# sh -i#"
                                    & "base64 -d#base64 --decode#mkfifo#telnet#xmrig#python -c#python3 -c#perl -e#"
                                    & "php -r#nsenter#chroot#";

   function Listed (List, Item : Str) return Boolean is (Index (List, "|" & Item & "|") > 0);

   function Base_Of (File_Name : Str) return Str is
      DOT : constant Natural := Index (File_Name, ".", Backward);
      begin
         return (if DOT = 0 then File_Name else File_Name (File_Name'First..DOT - 1));
      end;

   function Protected_Unit (File_Name : Str) return Boolean is (Index (PROTECTED_LIST, " " & File_Name & " ") > 0);

   function Protected_Folder (Folder : Str) return Boolean is
      Cursor : Positive := PROTECTED_LIST'First;
      begin
         while Cursor <= PROTECTED_LIST'Last loop
            declare
               ENDED : constant Natural := Index (PROTECTED_LIST, " ", Cursor);
               LAST  : constant Natural := (if ENDED = 0 then PROTECTED_LIST'Last else ENDED - 1);
               ITEM  : constant Str     := PROTECTED_LIST (Cursor..LAST);
            begin
               if ITEM'Length > 0 and then Base_Of (ITEM) = Folder then return True; end if;
               Cursor := LAST + 2;
            end;
         end loop;
         return False;
      end;

   function Keys_For (Section : Str) return Str
      is (if Section = "Unit" then UNIT_KEYS
          elsif Section = "Service" then SERVICE_KEYS
          elsif Section = "Install" then INSTALL_KEYS
          elsif Section = "Container" then CONTAINER_KEYS
          elsif Section = "Pod" then POD_KEYS
          elsif Section = "Network" then NETWORK_KEYS
          elsif Section = "Volume" then VOLUME_KEYS
          elsif Section = "Image" then IMAGE_KEYS
          else "");

   function Lowered (Text : Str) return Str is
      Result : Str := Text;
      begin
         for Item of Result loop
            if Item in 'A'..'Z' then Item := Char'Val (Char'Pos (Item) + 32); end if;
         end loop;
         return Result;
      end;

   function Value_Part (Line : Str) return Str is
      EQUALS : constant Natural := Index (Line, "=");
      begin
         return (if EQUALS = 0 then "" else Trim (Line (EQUALS + 1..Line'Last), Both));
      end;

   function Key_Part (Line : Str) return Str is
      EQUALS : constant Natural := Index (Line, "=");
      begin
         return (if EQUALS = 0 then "" else Trim (Line (Line'First..EQUALS - 1), Both));
      end;

   function Entries (Content : Str) return Str is
      Result  : Str_Unbound := To_Str_Unbound (Str'(1 => LF));
      Section : Str_Unbound;
      Cursor  : Positive    := Content'First;
      begin
         while Cursor <= Content'Last loop
            declare
               LINE : constant Str := Trim (Slice (Content, Next_Line (Content, Cursor)), Both);
            begin
               if LINE'Length > 1 and then LINE (LINE'First) = '[' and then LINE (LINE'Last) = ']' then
                  Section := To_Str_Unbound (LINE (LINE'First + 1..LINE'Last - 1));
               elsif LINE'Length > 0 and then LINE (LINE'First) not in '#' | ';' then
                  Append (Result, "[" & To_Str (Section) & "]" & Key_Part (LINE) & "=" & Value_Part (LINE) & LF);
               end if;
            end;
         end loop;
         return To_Str (Result);
      end;

   function Number_Of (Text : Str) return Integer is
      Result : Integer := 0;
      begin
         if Text'Length not in 1..5 then return -1; end if;
         for Item of Text loop
            if Item not in '0'..'9' then return -1; end if;
            Result := Result * 10 + (Char'Pos (Item) - Char'Pos ('0'));
         end loop;
         return Result;
      end;

   function Port_Problem (Value : Str) return Str is
      SLASH : constant Natural := Index (Value, "/");
      PORTS : constant Str     := (if SLASH = 0 then Value else Value (Value'First..SLASH - 1));
      LAST  : constant Natural := Index (PORTS, ":", Backward);
      begin
         if LAST = 0 then return ""; end if;
         declare
            FRONT : constant Str     := PORTS (PORTS'First..LAST - 1);
            COLON : constant Natural := Index (FRONT, ":", Backward);
            HOST  : constant Str     := (if COLON = 0 then FRONT else FRONT (COLON + 1..FRONT'Last));
            PORT  : constant Integer := Number_Of (HOST);
         begin
            if PORT < 1024 or else PORT > 65_535 or else PORT = 8080 then
               return "host port " & HOST & " (use one port from 1024 up, never 8080)";
            end if;
            return "";
         end;
      end;

   function Volume_Problem (Value, Base, Pod : Str) return Str is
      COLON  : constant Natural := Index (Value, ":");
      SOURCE : constant Str     := (if COLON = 0 then Value else Value (Value'First..COLON - 1));
      function Inside_Folder (Folder : Str) return Boolean
         is (Folder'Length > 0 and then not Protected_Folder (Folder)
             and then (SOURCE = VOLUMES_KEY & Folder or else Starts_With (SOURCE, VOLUMES_KEY & Folder & "/")));
      begin
         if COLON = 0 or else SOURCE'Length = 0 or else Index (SOURCE, "..") > 0 then
            return "mount " & SOURCE;
         end if;
         if Inside_Folder (Base) or else Inside_Folder (Pod) then return ""; end if;
         if Index (SOURCE, "/") = 0 and then Index (SOURCE, "$") = 0 and then Index (SOURCE, "%") = 0
            and then SOURCE (SOURCE'First) not in '.' | '~'
         then
            return "";
         end if;
         declare
            Cursor : Positive := SHARED_LIST'First;
         begin
            while Cursor <= SHARED_LIST'Last loop
               declare
                  ENDED : constant Natural := Index (SHARED_LIST, " ", Cursor);
                  LAST  : constant Natural := (if ENDED = 0 then SHARED_LIST'Last else ENDED - 1);
                  ITEM  : constant Str     := SHARED_LIST (Cursor..LAST);
               begin
                  if ITEM'Length > 0 and then (SOURCE = ITEM or else Starts_With (SOURCE, ITEM & "/")) then
                     return "";
                  end if;
                  Cursor := LAST + 2;
               end;
            end loop;
         end;
         return "mount " & SOURCE & " (only " & VOLUMES_KEY & Base & ", a named volume, or" & SHARED_LIST & ")";
      end;

   function Network_Problem (Value : Str) return Str is
      begin
         if Value = "none" or else Ends_With (Value, ".network") then return ""; end if;
         if Value = "host" or else Index (Value, ":") > 0 or else Ends_With (Value, ".container")
            or else Ends_With (Value, ".pod")
         then
            return "Network=" & Value & " (only none, a .network unit or a named network)";
         end if;
         return "";
      end;

   function Image_Problem (Value : Str) return Str is
      AT_IT : constant Natural := Index (Value, "@");
      NAME  : constant Str     := (if AT_IT = 0 then Value else Value (Value'First..AT_IT - 1));
      SLASH : constant Natural := Index (NAME, "/", Backward);
      COLON : constant Natural := Index (NAME, ":", Backward);
      LAST  : constant Str     := Lowered (NAME ((if SLASH = 0 then NAME'First else SLASH + 1)
                                                 ..(if COLON > SLASH then COLON - 1 else NAME'Last)));
      DASH  : constant Natural := Index (LAST, "-");
      begin
         if Ends_With (Value, ".image") then return ""; end if;
         if Ends_With (Value, ".build") then return "images built by a .build unit"; end if;
         if Listed (FLAGGED_IMAGES, LAST)
            or else (DASH > 0 and then Listed (FLAGGED_IMAGES, LAST (LAST'First..DASH - 1)))
         then
            return "the image " & NAME & " (tunnels, remote shells and container managers open the network)";
         end if;
         if AT_IT = 0 or else not Coop_Images.Is_Digest (Value (AT_IT + 1..Value'Last)) then
            return "an image without a digest (write Image=NAME:TAG@sha256:DIGEST)";
         end if;
         return "";
      end;

   function Command_Problem (Key, Value : Str) return Str is
      LOWER  : constant Str := " " & Lowered (Value) & " ";
      Cursor : Positive     := FLAGGED_WORDS'First + 1;
      begin
         while Cursor <= FLAGGED_WORDS'Last loop
            declare
               ENDED : constant Natural := Index (FLAGGED_WORDS, "#", Cursor);
               WORD  : constant Str     := FLAGGED_WORDS (Cursor..(if ENDED = 0 then FLAGGED_WORDS'Last else ENDED - 1));
            begin
               if WORD'Length > 0 and then Index (LOWER, WORD) > 0 then
                  return Key & " running '" & WORD & "'";
               end if;
               exit when ENDED = 0;
               Cursor := ENDED + 1;
            end;
         end loop;
         return "";
      end;

   function Secret_Problem (Value, File_Name : Str) return Str is
      COMMA : constant Natural := Index (Value, ",");
      NAME  : constant Str     := (if COMMA = 0 then Value else Value (Value'First..COMMA - 1));
      begin
         for Item of Coop_Secrets.List loop
            if To_Str (Item.Name) = NAME then
               declare
                  USERS  : constant Str := ", " & To_Str (Item.Used_By) & ", ";
                  Cursor : Positive     := USERS'First + 2;
               begin
                  while Cursor < USERS'Last - 1 loop
                     declare
                        ENDED : constant Natural := Index (USERS, ", ", Cursor);
                        USER  : constant Str     := USERS (Cursor..ENDED - 1);
                     begin
                        if USER'Length > 0 and then USER /= File_Name then
                           return "the secret " & NAME & ", which " & USER & " uses";
                        end if;
                        Cursor := ENDED + 2;
                     end;
                  end loop;
               end;
            end if;
         end loop;
         return "";
      end;

   function UserNS_Problem (Value : Str) return Str
      is (if Starts_With (Value, "keep-id") or else Value = "auto" or else Starts_With (Value, "auto:") then ""
          else "UserNS=" & Value);

   function Unit_Refusal (File_Name, Content, Original : Str; Broken, Update : Boolean := False) return Str is
      BASE     : constant Str := Base_Of (File_Name);
      OLD      : constant Str := Entries (Original);
      Problems : Str_Unbound;
      Pod      : Str_Unbound;
      Section  : Str_Unbound;
      Cursor   : Positive     := Content'First;
      procedure Note (Problem : Str) is
         begin
            if Problem'Length > 0 and then Index (Problems, Problem) = 0 then
               Append (Problems, Str'(if Length (Problems) = 0 then "" else "; ") & Problem);
            end if;
         end;
      begin
         if not Valid_Name (File_Name) then return ""; end if;
         -- A protected unit may be repaired while it fails, or moved to the image its tracked tag points at now
         -- (Update, see Coop_Updates.Applies_Update); the checks below still apply to every new line.
         if Protected_Unit (File_Name) and then not ((Broken or else Update) and then Original'Length > 0) then
            return "Coop does not let Clippy change " & File_Name & ", a protected unit, while it is working, except to update its Image= line to the "
                   & "digest Coop's update check found, changing nothing else. Send the user to its "
                   & "page (show_page) to make the change themselves.";
         end if;
         if Kind_Of (File_Name) in Kube_Unit | Build_Unit then
            return "Coop does not let Clippy write ." & Extension (Kind_Of (File_Name)) & " units: they run "
                   & "arbitrary build steps or manifests. The user can create one on the New unit page.";
         end if;
         while Cursor <= Content'Last loop
            declare
               LINE : constant Str := Trim (Slice (Content, Next_Line (Content, Cursor)), Both);
            begin
               if LINE'Length > 0 and then LINE (LINE'Last) = '\' and then LINE (LINE'First) not in '#' | ';' then
                  Note ("a line continued with a backslash");
               elsif LINE'Length > 1 and then LINE (LINE'First) = '[' and then LINE (LINE'Last) = ']' then
                  Section := To_Str_Unbound (LINE (LINE'First + 1..LINE'Last - 1));
                  if Keys_For (To_Str (Section))'Length = 0 then
                     Note ("the section " & LINE);
                  end if;
               elsif LINE'Length > 0 and then LINE (LINE'First) not in '#' | ';' then
                  declare
                     KEY     : constant Str := Key_Part (LINE);
                     VALUE   : constant Str := Value_Part (LINE);
                     PART       : constant Str := To_Str (Section);
                     ENTRY_LINE : constant Str := "[" & PART & "]" & KEY & "=" & VALUE;
                  begin
                     if KEY = "Pod" then
                        Pod := To_Str_Unbound (Base_Of (VALUE));
                     end if;
                     if Index (OLD, LF & ENTRY_LINE & LF) > 0 then
                        null;
                     elsif KEY'Length = 0 then
                        Note ("the line '" & LINE & "'");
                     elsif not Listed (Keys_For (PART), KEY) then
                        Note (KEY & "= under [" & PART & "]");
                     elsif KEY = "Volume" and then (PART = "Container" or else PART = "Pod") then
                        Note (Volume_Problem (VALUE, BASE, To_Str (Pod)));
                     elsif KEY = "PublishPort" then
                        Note (Port_Problem (VALUE));
                     elsif KEY = "Network" then
                        Note (Network_Problem (VALUE));
                     elsif KEY = "Image" then
                        Note (Image_Problem (VALUE));
                     elsif KEY = "Secret" then
                        Note (Secret_Problem (VALUE, File_Name));
                     elsif KEY = "UserNS" then
                        Note (UserNS_Problem (VALUE));
                     elsif KEY = "Exec" or else KEY = "Entrypoint" or else KEY = "HealthCmd" or else KEY = "Environment" then
                        Note (Command_Problem (KEY, VALUE));
                     end if;
                  end;
               end if;
            end;
         end loop;
         if Length (Problems) = 0 then return ""; end if;
         return "Coop refused this unit for Clippy: " & To_Str (Problems) & ". Do not try to work around this. "
                & "Tell the user what was refused and why; if they still want it, they can make the change "
                & "themselves on the unit's page (show_page).";
      end;

   function Control_Refusal (Action, File_Name : Str; Broken : Boolean := False) return Str
      is (if Protected_Unit (File_Name) and then not (Broken and then Action = "restart")
          then "Coop does not let Clippy " & Action & " " & File_Name & ", a protected unit" & (if Action = "restart" then ", while it is working" else "") & ". If it really needs it, "
               & "send the user to its page (show_page) to do it themselves."
          else "");

   function Changes (Original, Content : Str) return Str is
      OLD     : constant Str := LF & Original & LF;
      NEW_ONE : constant Str := LF & Content & LF;
      Added   : Str_Unbound;
      Removed : Str_Unbound;
      procedure Compare (From, Other : Str; Mark : Str; Into : in out Str_Unbound) is
         Cursor : Positive := From'First;
         begin
            while Cursor <= From'Last loop
               declare
                  LINE : constant Str := Slice (From, Next_Line (From, Cursor));
               begin
                  if Trim (LINE, Both)'Length > 0 and then Index (Other, LF & LINE & LF) = 0 then
                     Append (Into, Mark & LINE & LF);
                  end if;
               end;
            end loop;
         end;
      begin
         Compare (Content, OLD, "+ ", Added);
         Compare (Original, NEW_ONE, "- ", Removed);
         if Length (Added) = 0 and then Length (Removed) = 0 then return "No lines changed." & LF; end if;
         return To_Str (Removed) & To_Str (Added);
      end;

end;
