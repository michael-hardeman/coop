with Sparrow; use Sparrow;

package Coop_Chat is

   MAX_TURNS  : constant := 160;
   MAX_EVENTS : constant := 48;
   MAX_CALLS  : constant := 8;

   -----------
   -- Turns --
   -----------

   type Turn_Kind is (User_Text, Assistant_Text, Tool_Call, Tool_Result);

   type Turn is record
         Kind    : Turn_Kind := User_Text;
         Text    : Str_Unbound;
         Context : Str_Unbound;
         Id      : Str_Unbound;
         Name    : Str_Unbound;
         Raw     : Str_Unbound;
         Done    : Boolean   := False;
      end record;

   type Turn_List is array (1..MAX_TURNS) of Turn;

   type Conversation is record
         Turns   : Turn_List;
         Count   : Natural := 0;
         Allowed : Str_Unbound;
         Tag     : Str_Unbound;
      end record;

   procedure Append  (This : in out Conversation; Item : Turn);
   function  Pending (This : Conversation) return Natural;
   function  Allows  (This : Conversation; Tool_Name : Str) return Boolean;
   procedure Allow   (This : in out Conversation; Tool_Name : Str);

   -------------
   -- Replies --
   -------------

   type Stop_Kind is (Finished, Wants_Tools, Truncated, Refused, Failed);

   type Call is record
         Id        : Str_Unbound;
         Name      : Str_Unbound;
         Arguments : Str_Unbound;
      end record;

   type Call_List is array (1..MAX_CALLS) of Call;

   type Reply is record
         Stop       : Stop_Kind := Failed;
         Text       : Str_Unbound;
         Raw        : Str_Unbound;
         Calls      : Call_List;
         Call_Count : Natural   := 0;
         Failure    : Str_Unbound;
      end record;

   ------------
   -- Events --
   ------------

   type Event_Kind is (User_Event, Say_Event, Tool_Event, Ask_Event, Navigate_Event, Animate_Event, Error_Event);

   type Event is record
         Kind   : Event_Kind := Say_Event;
         Text   : Str_Unbound;
         Detail : Str_Unbound;
      end record;

   type Event_Array is array (1..MAX_EVENTS) of Event;

   type Event_List is record
         Items : Event_Array;
         Count : Natural := 0;
      end record;

   procedure Add     (This : in out Event_List; Kind : Event_Kind; Text : Str; Detail : Str := "");
   function  To_Json (This : Event_List) return Str;

end;
