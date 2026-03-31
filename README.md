 CS258 COURSEWORK

**DESIGN CHOICES:** <br>
The tables presented in the coursework are suitable for table design, however there are various areas that need small improvements. The most important improvement that is needed is in regards to the ticket table. Currently, the ticket's primary key is the ticketid, which serves fairly well. However the problem comes in with regards to associated customer details. A customer can be uniquely identified by their email, and their name for the email used is the same each time. This imposes a transitive relationship between the customeremail and the name, which violates a key requirement to define a database as 3rd Normal form. This requirement is that all nonkeys must depend soley on the primary key, which name does not. Name is dependent both on customeremail and ticketid. We can solve this in a similar manner to how acts, gigs and act_gig are implemented. Act_gig is a table that turns acts and gigs from a many to many relationship, to a one to many, many to one relationship. This is key, as it enforces that everything unique about a act and a gig, so all details are wholly dependent on each respective primary key. I would introduce two new tables and change the attributes of the tickets table:

Table: tickets<br>
-ticketid PRIMARY KEY<br>
-gigid REFERENCES gig<br>
-pricetype<br>

Table ticket_customer<br>
-ticketid REFERENCES ticket<br>
-customerid REFERENCES customer<br>
-cost<br>

Table: customer<br>
-customerid PRIMARY KEY<br>
-customername<br>
-customeremail<br>
--other personal details perhaps<br>

This allows for customers to buy multiple tickets, in a way that won't make a many to many relationship between tables.
As for other changes and improvements to the database design, there are a few type changes that may be more useful and relfective of real world data. For example, all cost/price entries, should be float, as to enable pennies and pounds rather than just pounds (assuming english currency). Additionally, I would change the name of gigdate to gigtime, as its actually the time of the gig, not the date of the gig, and its totally confusing.
Otherwise, those are all of the changes that would be made to the structure of the database. The most crucial is the seperation of ticket and customer, which would have certainly streamlined later options.

**OPTIONS:**<br>
Each of the options were tackled in various ways that are explained in more depth about how they work inside of the comments of the SQL document. What will be covered here in the read me is why I approached each option the way that I did. <br>

OPTION 1: <br>
There is incredibly little to explain here, as it is a simple act of finding the actname, ontime and the offtime for a specific gigid. We gather this information from a join of act with act_gig. We then gather: <br>
actname from act, <br>
ontime from act_gig <br>
offtime from ontime + duration (as an interval) from act_gig.

OPTION 2: <br>
There is substantially more to explain here. As the database will be in a stable/safe state from before the options are called, we can infer that we only must check the state of the database being secure on updates from 2,3 and 4. This means for 2, instead of implementing the constraints as triggers, I implemented the constraints as a larger function within the SQL file. This function checks each constraint that is upheld for the whole database (see the SQL file for more detail). Hence the method to go about this problem is to set a save point, turn off autocommit, and in the event that the database is ever in a state that is not in line with the specification, we proceed to rollback. The reason this is primarily done within java, rather than within an SQL function, is just the process of inserting and rolling back is easier through that interface. The code checks that on a trigger, the act_gig is inserted (ensuring natural constraints are enforced), and if broken it will rollback and end the function. If it inserts all act_gigs without issue, it will then check the overall state of the database, deciding on whether it follows the given constraints.

OPTION 3: <br>
This option is fairly easy to follow, as there was simple 3 conditions to check and be met to see if it was the tikcet should be inserted into the database. The conditions are: <br>
There are tickets avaliable to buy, as defined by the capacity of the venue being attended as you can't attend an event there is no space for. <br>
The gig is GoingAhead and not Cancelled, as you can't attend an event that is cancelled. <br>
The price type selected exists within the database, as you can't pay for a ticket that does not exist. <br>

OPTION 4: <br>
This next option similarly has 3 conditions to check, which can be easily figured out using the specification. <br>
If the act is a headline act, we must cancel the gig. <br>
If the act is the first act, we must cancel the gig. Note: this is because it violates the specification that the first act in the gig has the same ontime as gigdate. <br>
If when we have deleted the act, there is a gap greater than 20 mins between the acts (Use from function in option2). <br>
The first two are gathered from two views of headlines and firstacts, which were made as views over CTEs as they were used multiple times throughout the rest of the coursework. Now this option 4 is not optimal, as we return values while also affecting the database, which can be done in postgresql, but is seen as bad practise. The reason this is done is because of the strange requirements from java, needing either null or a list, rather than a consistent output. While with some careful manipulation, we can perhaps find a way to limit the updates to a procedure, I found it unnecessarily complicated and awkward to work with. Hence, I implemted the update and deletion to occur, and the return of a yes (1), no (0) value to tell java what to return to the user.

OPTION 5: <br>
This option has little to discuss other than my interpretation of the formula we are tasked to work out. As we are asked to find the number of tickets needed to sell, we simply calculate their expendature, what money they have made, and then the division by cost of a standard ticket. There are two edge cases that are considered here. If no tickets have been sold for an event, we need to set the value to 0, so that a null calculation is not made. However, the more important edge case is if the cost of the ticket is 0, aka the event is free. If this is the case, we would end up dividing by 0, and even conceptually it doens't make sense that they could sell enough tickets to make a profit, as they aren't selling anything. Hence my interpretation was simple, as I would assume they are not trying to sell any at all, and so they need to in theory only sell 0, which is what is returned.

OPTION 6: <br>
This option is primarily described inside of the SQL document, as there were little places where a decision had to be made. With the test data excluding years that sold 0 tickets, I assumed that we exclude them from our answer as well. Additionally, the reason CTEs are used here instead of views, as because scoped views are rather poor practise, and we only need an alias to reference over and over. Finally, the only other significant choice made for this option that is not detailed in the SQL, is  the assumption that we only look at gigs that are going ahead, as cancelled ones would not have happened and hence should not be counted.

OPTION 7: <br>
This is similar to option 6 in which much of the logic is described inside of the SQL doc, with little to no choices and interpretations being made. Once more CTEs are used again, as well as a careful use of subqueries that made explicit reference to itself outside of the table, which was complicated and difficult to maneuver around. Additionally the way that the table was ordered was through an invisible column that contained the necessary data to order the answer, which I found to be the best way to ensure that the result is as desired.

OPTION 8: <br>
The final option was similar to number 5, only requiring the interpretation of what is economically feasible. My mathematical interpretation of economically feasible was: <br>
average ticket cost * capacity of venue >= fee of the act + the venue cost <br>
This then was easy to implement, as we just used a variable to hold the average cost of all the tickets as found with the aggregate function. As for finding tickets required, it was a simple rearrangement of the equation above, solving for instead of capacity of the venue, solving for the number of tickets needed to sell. This was then trivially ordered, as described in the SQL document.

(For more specific notes on implementation see the SQL comments).