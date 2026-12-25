with Sparrow.Http; use Sparrow.Http;
with Sparrow.Json; use Sparrow.Json;
with Coop_Json;    use Coop_Json;
with Coop_Tools;   use Coop_Tools;

package body Coop_Openai is

   SETTINGS : constant Client_Settings := (Timeout => TIMEOUT, others => <>);

   -------------
   -- Request --
   -------------

   function Text_Of (Item : Str_Unbound) return Str_UTF8 is (Str_UTF8 (To_Str (Item)));

   procedure Write_Tools (Writer : in out Builder) is
      begin
         Key (Writer, "tools");
         Begin_Array (Writer);
         for Item in Tool loop
            Begin_Object (Writer);
            Member (Writer, "type", "function");
            Key (Writer, "function");
            Begin_Object (Writer);
            Member (Writer, "name",        Str_UTF8 (Name_Of (Item)));
            Member (Writer, "description", Str_UTF8 (Description (Item)));
            Key (Writer, "parameters");
            Raw_Value (Writer, Str_UTF8 (Parameters (Item)));
            End_Object (Writer);
            End_Object (Writer);
         end loop;
         End_Array (Writer);
      end;

   procedure Write_Calls (Writer : in out Builder; Talk : Conversation; First : Positive; Last : in out Natural) is
      begin
         Key (Writer, "tool_calls");
         Begin_Array (Writer);
         Last := First - 1;
         while Last < Talk.Count and then Talk.Turns (Last + 1).Kind = Tool_Call loop
            Last := Last + 1;
            Begin_Object (Writer);
            Member (Writer, "id",   Text_Of (Talk.Turns (Last).Id));
            Member (Writer, "type", "function");
            Key (Writer, "function");
            Begin_Object (Writer);
            Member (Writer, "name",      Text_Of (Talk.Turns (Last).Name));
            Member (Writer, "arguments", Text_Of (Talk.Turns (Last).Text));
            End_Object (Writer);
            End_Object (Writer);
         end loop;
         End_Array (Writer);
      end;

   procedure Write_Messages (Writer : in out Builder; Talk : Conversation; Instructions : Str) is
      Position : Positive := 1;
      Last     : Natural  := 0;
      begin
         Key (Writer, "messages");
         Begin_Array (Writer);
         Begin_Object (Writer);
         Member (Writer, "role",    "system");
         Member (Writer, "content", Str_UTF8 (Instructions));
         End_Object (Writer);
         while Position <= Talk.Count loop
            declare
               ITEM : Turn renames Talk.Turns (Position);
            begin
               Begin_Object (Writer);
               case ITEM.Kind is
                  when User_Text =>
                     Member (Writer, "role", "user");
                     Member (Writer, "content",
                             Text_Of (ITEM.Text)
                             & (if Length (ITEM.Context) = 0 then ""
                                else Str_UTF8 (LF & LF & "(The user is looking at " & To_Str (ITEM.Context) & ")")));
                     Position := Position + 1;
                  when Assistant_Text | Tool_Call =>
                     Member (Writer, "role", "assistant");
                     Member (Writer, "content", (if ITEM.Kind = Assistant_Text then Text_Of (ITEM.Text) else ""));
                     if ITEM.Kind = Assistant_Text then Position := Position + 1; end if;
                     if Position <= Talk.Count and then Talk.Turns (Position).Kind = Tool_Call then
                        Write_Calls (Writer, Talk, Position, Last);
                        Position := Last + 1;
                     end if;
                  when Tool_Result =>
                     Member (Writer, "role",         "tool");
                     Member (Writer, "tool_call_id", Text_Of (ITEM.Id));
                     Member (Writer, "content",      Text_Of (ITEM.Text));
                     Position := Position + 1;
               end case;
               End_Object (Writer);
            end;
         end loop;
         End_Array (Writer);
      end;

   function Request (Model : Str; Talk : Conversation; Instructions : Str) return Str is
      Output : aliased Buffer;
      Writer : Builder (Output'Access);
      begin
         Begin_Object (Writer);
         Member (Writer, "model",      Str_UTF8 (Model));
         Member (Writer, "max_tokens", Long (MAX_TOKENS));
         Write_Messages (Writer, Talk, Instructions);
         Write_Tools (Writer);
         End_Object (Writer);
         declare
            RESULT : constant Str := Content (Output);
         begin
            Free (Output);
            return RESULT;
         end;
      end;

   --------------
   -- Response --
   --------------

   procedure Read_Reply (Source : Str; Result : in out Reply) is
      Item    : Coop_Json.Tree := Parse (Source);
      Choice  : Node_Count;
      Message : Node_Count;
      Calls   : Node_Count;
      Next    : Node_Count;
      begin
         if Item = null then
            Result.Failure := To_Str_Unbound ("The provider sent a reply that is not JSON.");
            return;
         end if;
         Choice  := First_Child (Item.all, Find (Item.all, "choices"));
         Message := (if Choice = NO_NODE then NO_NODE else Find (Item.all, "message", Choice));
         if Message = NO_NODE then
            Result.Failure := To_Str_Unbound ("The provider's reply has no message.");
            Free (Item);
            return;
         end if;
         Result.Text := To_Str_Unbound (Str (Text (Item.all, "content", From => Message)));
         Calls       := Find (Item.all, "tool_calls", Message);
         Next        := (if Kind_Of (Item.all, Calls) = Array_Kind then First_Child (Item.all, Calls) else NO_NODE);
         while Next /= NO_NODE and then Result.Call_Count < MAX_CALLS loop
            Result.Call_Count                := Result.Call_Count + 1;
            Result.Calls (Result.Call_Count) :=
               (Id        => To_Str_Unbound (Str (Text (Item.all, "id",                 From => Next))),
                Name      => To_Str_Unbound (Str (Text (Item.all, "function.name",      From => Next))),
                Arguments => To_Str_Unbound (Str (Text (Item.all, "function.arguments", From => Next))));
            Next := Next_Sibling (Item.all, Next);
         end loop;
         declare
            FINISH : constant Str := Str (Text (Item.all, "finish_reason", From => Choice));
         begin
            Result.Stop := (if Result.Call_Count > 0  then Wants_Tools
                            elsif FINISH = "length"   then Truncated
                            elsif FINISH = "content_filter" or else Length (Result.Text) = 0
                                                      then Refused
                            else Finished);
         end;
         Free (Item);
      end;

   procedure Complete (Base_Url, Key, Model : Str; Talk : Conversation; Instructions : Str; Result : in out Reply) is
      Answer : Client_Response;
      begin
         Post (Base_Url & "/chat/completions",
               Request (Model, Talk, Instructions),
               Answer,
               Headers => "Authorization: Bearer " & Key,
               Using   => SETTINGS);
         if Status (Answer) /= 200 then
            Result.Stop    := Failed;
            Result.Failure := To_Str_Unbound ("The provider answered " & Image (Integer (Status (Answer))) & ": "
                                              & Head (Content (Answer), Integer'Min (Content (Answer)'Length, 400)));
            return;
         end if;
         Read_Reply (Content (Answer), Result);
      exception
         when Request_Error =>
            Result.Stop    := Failed;
            Result.Failure := To_Str_Unbound ("Could not reach " & Base_Url & ".");
      end;

end;
